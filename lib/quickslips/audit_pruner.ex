defmodule QuickSlips.AuditPruner do
  @moduledoc """
  Deletes the old events of the audit log (the sign-ins, the wrong passwords, the changes of password and the sessions
  that Dwarpal records, with the IP address), so that they are not kept for ever: `Dwarpal.Audit.prune/1` does the deleting
  and this process calls it once a day. The privacy page tells people how long the events are kept; that number is
  `config :quickslips, :audit_retention_days` (180), read when the process starts.

  ## When it runs

  The first run comes `first_run_seconds` after the application starts (not at the very moment of the start, when a
  release is still migrating the database), and then every `interval_seconds` (a day), each time with up to
  `jitter_seconds` more, so that machines that started together do not all delete at the same second. The times are in
  `config :quickslips, QuickSlips.AuditPruner`:

      config :quickslips, QuickSlips.AuditPruner,
        enabled: true, first_run_seconds: 300, interval_seconds: 86_400, jitter_seconds: 900

  `enabled: false` (the tests) keeps it out of the supervision tree; a test that wants one starts it itself, with its own
  options (`start_link/1` takes the same keys, in milliseconds as `first_run_ms`, `interval_ms` and `jitter_ms`, and a
  `:prune` function that takes the days and returns the count).

  ## When something goes wrong

  The work is done inside a `try`: a database error or a crash in `prune` is logged and the next day tries again; it never
  stops the process, and if the process itself is killed its supervisor starts it again. A retention that is not a whole
  number above zero deletes nothing: it is logged each time instead, so that a wrong value in the configuration is seen and
  is not read as "delete everything".
  """
  use GenServer

  require Logger

  @default_retention_days 180

  ## Starting

  def child_spec(opts) do
    %{
      id: Keyword.get(opts, :id, __MODULE__),
      start: {__MODULE__, :start_link, [opts]},
      type: :worker
    }
  end

  @doc """
  The child to put in the supervision tree: a list with the process, or nothing when the configuration says
  `enabled: false`.
  """
  def children do
    config = Application.get_env(:quickslips, __MODULE__, [])

    if Keyword.get(config, :enabled, true) do
      [
        {__MODULE__,
         first_run_ms: seconds(config, :first_run_seconds, 300),
         interval_ms: seconds(config, :interval_seconds, 86_400),
         jitter_ms: seconds(config, :jitter_seconds, 900)}
      ]
    else
      []
    end
  end

  defp seconds(config, key, default), do: Keyword.get(config, key, default) * 1000

  @doc """
  Starts the process. Options: `:retention_days` (default the configured one), `:first_run_ms`, `:interval_ms`,
  `:jitter_ms`, `:prune` (default `&Dwarpal.Audit.prune/1`), `:name` (default the module's name; `nil` for none).
  """
  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, if(name, do: [name: name], else: []))
  end

  @doc "The retention that is configured, in days (whatever the value is, even a wrong one)."
  def configured_retention_days,
    do: Application.get_env(:quickslips, :audit_retention_days, @default_retention_days)

  ## The work, on its own so that it can be tried

  @doc """
  Prunes once, for `days` days, with `prune` (`&Dwarpal.Audit.prune/1` by default). Returns `{:ok, count}`, `:skipped` when
  `days` is not a whole number above zero, or `{:error, reason}` when `prune` failed. Logs what it did and never raises.
  """
  def run(days, prune \\ &Dwarpal.Audit.prune/1)

  def run(days, prune) when is_integer(days) and days > 0 do
    count = prune.(days)
    Logger.info("audit log: deleted #{count} event(s) older than #{days} days")
    {:ok, count}
  rescue
    error ->
      Logger.error("audit log: the pruning failed: " <> Exception.message(error))
      {:error, error}
  catch
    kind, reason ->
      Logger.error("audit log: the pruning failed: " <> Exception.format_banner(kind, reason))
      {:error, {kind, reason}}
  end

  def run(days, _prune) do
    Logger.warning(
      "audit log: nothing is pruned, :audit_retention_days must be a whole number above zero, not #{inspect(days)}"
    )

    :skipped
  end

  ## The process

  @impl true
  def init(opts) do
    state = %{
      days: Keyword.get_lazy(opts, :retention_days, &configured_retention_days/0),
      prune: Keyword.get(opts, :prune, &Dwarpal.Audit.prune/1),
      interval_ms: Keyword.get(opts, :interval_ms, 86_400_000),
      jitter_ms: Keyword.get(opts, :jitter_ms, 0)
    }

    schedule(Keyword.get(opts, :first_run_ms, 300_000), state.jitter_ms)
    {:ok, state}
  end

  @impl true
  def handle_info(:prune, state) do
    run(state.days, state.prune)
    schedule(state.interval_ms, state.jitter_ms)
    {:noreply, state}
  end

  def handle_info(_other, state), do: {:noreply, state}

  defp schedule(ms, jitter_ms),
    do:
      Process.send_after(
        self(),
        :prune,
        ms + if(jitter_ms > 0, do: :rand.uniform(jitter_ms), else: 0)
      )
end
