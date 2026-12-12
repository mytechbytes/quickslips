defmodule QuickSlips.AuditPrunerTest do
  # Not async: the application settings (the retention) belong to the whole application, and log capture is global.
  use QuickSlips.DataCase, async: false

  import ExUnit.CaptureLog

  alias Dwarpal.Audit.Event
  alias QuickSlips.AuditPruner
  alias QuickSlips.Repo

  # The tests log at :warning; the count of what was deleted is an :info line, which these tests read.
  setup do
    previous = Logger.level()
    Logger.configure(level: :info)
    on_exit(fn -> Logger.configure(level: previous) end)
  end

  # An event of the audit log that happened `days_ago` days ago.
  defp event(action, days_ago) do
    Dwarpal.Audit.log(action, ip: "203.0.113.5")

    %Event{id: id} = Repo.one!(from e in Event, where: e.action == ^action)

    at = DateTime.utc_now(:second) |> DateTime.add(-days_ago * 86_400 - 60, :second)
    Repo.update_all(from(e in Event, where: e.id == ^id), set: [inserted_at: at])
    id
  end

  defp actions, do: Repo.all(from e in Event, select: e.action, order_by: e.action)

  describe "run/2, the work" do
    test "deletes only the events older than the retention, and says how many" do
      event("old.one", 200)
      event("old.two", 181)
      event("recent.edge", 179)
      event("recent.today", 0)

      log = capture_log(fn -> assert {:ok, 2} = AuditPruner.run(180) end)

      assert actions() == ["recent.edge", "recent.today"]
      assert log =~ "deleted 2 event(s) older than 180 days"
    end

    test "deletes nothing when nothing is old, and says 0" do
      event("recent.today", 1)

      log = capture_log(fn -> assert {:ok, 0} = AuditPruner.run(180) end)

      assert actions() == ["recent.today"]
      assert log =~ "deleted 0 event(s)"
    end

    test "follows the number of days it is given" do
      event("ten.days", 10)

      capture_log(fn -> assert {:ok, 0} = AuditPruner.run(30) end)
      assert actions() == ["ten.days"]

      capture_log(fn -> assert {:ok, 1} = AuditPruner.run(7) end)
      assert actions() == []
    end

    for bad <- [0, -5, nil, "180", 1.5, :forever] do
      test "deletes nothing and logs it when the retention is #{inspect(bad)}" do
        event("old.one", 400)

        log = capture_log(fn -> assert :skipped = AuditPruner.run(unquote(bad)) end)

        assert actions() == ["old.one"]
        assert log =~ "nothing is pruned"
        assert log =~ "whole number above zero"
      end
    end

    test "survives a failing prune: it logs the error and returns it" do
      log =
        capture_log([level: :error], fn ->
          assert {:error, %RuntimeError{message: "the database is gone"}} =
                   AuditPruner.run(180, fn _days -> raise "the database is gone" end)
        end)

      assert log =~ "the pruning failed: the database is gone"
    end

    test "survives an exit and a throw from the prune" do
      capture_log([level: :error], fn ->
        assert {:error, {:exit, :shutdown}} = AuditPruner.run(180, fn _ -> exit(:shutdown) end)
        assert {:error, {:throw, :oops}} = AuditPruner.run(180, fn _ -> throw(:oops) end)
      end)
    end
  end

  describe "the configuration" do
    test "keeps the events for 180 days and keeps the IP address of the sign-in events" do
      assert AuditPruner.configured_retention_days() == 180
      assert Dwarpal.Config.get([:audit, :store_ip]) == true
    end

    test "is not part of the supervision tree in the tests" do
      assert AuditPruner.children() == []
      assert Process.whereis(AuditPruner) == nil
    end

    test "is part of it when it is enabled, with the times of the configuration in milliseconds" do
      previous = Application.get_env(:quickslips, AuditPruner)

      on_exit(fn -> Application.put_env(:quickslips, AuditPruner, previous) end)

      Application.put_env(:quickslips, AuditPruner,
        enabled: true,
        first_run_seconds: 300,
        interval_seconds: 86_400,
        jitter_seconds: 900
      )

      assert [{AuditPruner, opts}] = AuditPruner.children()
      assert opts[:first_run_ms] == 300_000
      assert opts[:interval_ms] == 86_400_000
      assert opts[:jitter_ms] == 900_000
    end
  end

  describe "the process" do
    defp start_pruner(opts) do
      test = self()

      defaults = [
        name: nil,
        retention_days: 180,
        first_run_ms: 10,
        interval_ms: 3_600_000,
        jitter_ms: 0,
        prune: fn days ->
          send(test, {:pruned, days})
          3
        end
      ]

      start_supervised!({AuditPruner, Keyword.merge(defaults, opts)})
    end

    test "prunes shortly after it starts, with the configured retention, and logs the count" do
      log =
        capture_log(fn ->
          pid = start_pruner(retention_days: 90)
          assert_receive {:pruned, 90}, 1_000
          # The log line is written after the call returns: let the process finish its turn
          :sys.get_state(pid)
        end)

      assert log =~ "deleted 3 event(s) older than 90 days"
    end

    test "waits for the first run: nothing is deleted at the very moment it starts" do
      start_pruner(first_run_ms: 3_600_000)

      refute_receive {:pruned, _}, 100
    end

    test "prunes again after the interval" do
      capture_log(fn ->
        start_pruner(first_run_ms: 5, interval_ms: 20)

        assert_receive {:pruned, 180}, 1_000
        assert_receive {:pruned, 180}, 1_000
        assert_receive {:pruned, 180}, 1_000
      end)
    end

    test "reads the retention of the configuration when it starts, when it is not given" do
      previous = Application.get_env(:quickslips, :audit_retention_days)
      on_exit(fn -> Application.put_env(:quickslips, :audit_retention_days, previous) end)
      Application.put_env(:quickslips, :audit_retention_days, 45)
      test = self()

      capture_log(fn ->
        start_supervised!(
          {AuditPruner,
           name: nil,
           first_run_ms: 5,
           prune: fn days ->
             send(test, {:pruned, days})
             0
           end}
        )

        assert_receive {:pruned, 45}, 1_000
      end)
    end

    test "keeps running after a failing run, and tries again" do
      test = self()
      calls = :counters.new(1, [])

      failing_once = fn days ->
        :counters.add(calls, 1, 1)
        send(test, {:called, :counters.get(calls, 1)})
        if :counters.get(calls, 1) == 1, do: raise("the database is gone"), else: days
      end

      capture_log([level: :error], fn ->
        pid = start_pruner(first_run_ms: 5, interval_ms: 20, prune: failing_once)
        ref = Process.monitor(pid)

        assert_receive {:called, 1}, 1_000
        assert_receive {:called, 2}, 1_000
        refute_received {:DOWN, ^ref, _, _, _}
        assert Process.alive?(pid)
      end)
    end

    test "is started again by its supervisor when it is killed" do
      spec = {AuditPruner, name: nil, first_run_ms: 3_600_000, prune: fn _ -> 0 end}

      supervisor =
        start_supervised!(%{
          id: :pruner_supervisor,
          start: {Supervisor, :start_link, [[spec], [strategy: :one_for_one]]},
          type: :supervisor
        })

      [{AuditPruner, pid, :worker, _}] = Supervisor.which_children(supervisor)
      ref = Process.monitor(pid)

      Process.exit(pid, :kill)
      assert_receive {:DOWN, ^ref, :process, ^pid, :killed}

      new_pid = wait_for_restart(supervisor, pid)
      assert new_pid != pid
      assert Process.alive?(new_pid)
    end

    # The supervisor starts the new process at once; this looks until it is there (no sleeping).
    defp wait_for_restart(supervisor, old_pid, tries \\ 1_000) do
      case Supervisor.which_children(supervisor) do
        [{AuditPruner, pid, :worker, _}] when is_pid(pid) and pid != old_pid -> pid
        _ when tries > 0 -> wait_for_restart(supervisor, old_pid, tries - 1)
        _ -> flunk("the pruner was not started again")
      end
    end
  end
end
