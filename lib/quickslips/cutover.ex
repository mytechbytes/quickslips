defmodule QuickSlips.Cutover do
  @moduledoc """
  The move from the old sign-in tables to Dwarpal's, written and rehearsed (release 4), not run by anything.

  Nothing calls `run/1` except a person at a console, the release helpers (`QuickSlips.Release.cutover_dry_run/0`) and
  the tests: it is not in a migration, not in the boot of the application, and not in a deploy. A test checks that.

    * `report/0` - the preflight. Only reads, so it is safe on production at any time.
    * `run/1` - the data change, in one transaction: import the users into Dwarpal, point every owned table at the new
      ids, rewrite the stored upload paths, and rename the old user tables. With `dry_run: true` it does all of that and
      rolls it back. Run the dry run on a restored copy of production (never on production: the lock it takes would
      stop the site's writes).
    * `rename_uploads/2` - the folders of the uploads, after `run/1` has committed (files cannot be rolled back).

  What `run/1` does is in `QuickSlips.Cutover.Run`; the tables it changes, in `QuickSlips.Cutover.Tables`.
  """
  alias QuickSlips.Cutover.{Report, Run, Tables, Uploads}
  alias QuickSlips.Repo

  @doc """
  The preflight: counts, and the problems that would stop the cutover (`blocking`) and the things to know
  (`warnings`). Returns a plain map; `format/1` makes it text. `state` is `:pending` (the old tables are there),
  `:done` (the cutover has been run) or `:unknown`.
  """
  def report, do: Report.build()

  @doc """
  The data change. `dry_run: true` or `dry_run: false` must be given. Returns `{:ok, result}`, where the result says
  what was done (`changed: false` for a dry run, and for a second run, which finds nothing to do). Any failed check
  raises, and the transaction is rolled back with nothing changed.
  """
  def run(opts) do
    Run.call(Keyword.fetch!(opts, :dry_run))
  end

  @doc """
  The saved map `old id => new UUID` (a table the cutover leaves in place). Empty before the cutover.
  """
  def user_map do
    case Repo.query!("SELECT to_regclass('#{Tables.map_table()}') IS NOT NULL") do
      %{rows: [[true]]} ->
        %{rows: rows} =
          Repo.query!("SELECT old_id, new_id::text FROM #{Tables.map_table()} ORDER BY old_id")

        Map.new(rows, fn [old, new] -> {old, new} end)

      _ ->
        %{}
    end
  end

  @doc """
  Renames `<root>/<old id>` to `<root>/<new uuid>` for every pair of `map` (`user_map/0`). Options: `dry_run:` (required)
  and `root:` (the uploads folder of the site by default). Safe to run again: a folder that is already moved is
  skipped, and when both exist it is a conflict, which is reported and left alone. Nothing is overwritten or deleted.
  """
  def rename_uploads(map, opts) do
    Uploads.call(
      map,
      Keyword.fetch!(opts, :dry_run),
      Keyword.get_lazy(opts, :root, &QuickSlips.Uploads.root/0)
    )
  end

  @doc "Prints a report or a result for a person to read (`format/1`)."
  def print(value), do: value |> format() |> IO.puts()

  @doc "A report, a `run/1` result or a `rename_uploads/2` result as text."
  def format(%{state: :pending, anomalies: _} = report) do
    lines =
      [
        "Cutover preflight (only reads)",
        "",
        "Users: #{count(report.users)}",
        "Owned rows: #{count(report.owned)}",
        "Without a user: #{count(report.without_user)}",
        "Microsoft users: #{report.warnings.microsoft_users} (they sign in with Microsoft again: a decision)",
        "Already in dwarpal_users: #{report.warnings.dwarpal_users_already}",
        "",
        "Blocking problems: " <>
          if(report.blocking == [], do: "none", else: inspect(report.blocking))
      ] ++
        for(
          {name, value} <- Enum.sort(report.anomalies),
          value not in [[], %{}],
          do: "  #{name}: #{inspect(value)}"
        ) ++
        ["", "Uploads"] ++
        for({name, list} <- Enum.sort(report.warnings.uploads), do: "  #{name}: #{shown(list)}")

    Enum.join(lines, "\n")
  end

  def format(%{state: :done, tables: tables} = result) do
    lines =
      [
        if(result.dry_run,
          do: "Cutover DRY RUN (rolled back, nothing changed)",
          else: "Cutover done"
        ),
        "Users imported: #{result.users}"
      ] ++
        for(
          {table, t} <- Enum.sort(tables),
          do:
            "  #{table}: #{t.rows} rows, #{t.with_owner} with an owner, #{t.paths_rewritten} paths rewritten"
        ) ++
        [
          "Renamed: " <>
            Enum.map_join(result.legacy, ", ", fn {old, new} -> "#{old} -> #{new}" end)
        ]

    Enum.join(lines, "\n")
  end

  def format(%{state: state, changed: false} = result) when state in [:done, :unknown],
    do: "Nothing to do: the state is #{state}." <> if(result.dry_run, do: " (dry run)", else: "")

  def format(%{moved: _, conflicts: _} = result) do
    kind = if result.dry_run, do: "DRY RUN, nothing moved", else: "moved"

    [
      "Upload folders under #{result.root} (#{kind})",
      "  moved: #{length(result.moved)}   would move: #{length(result.would_move)}   already moved: #{length(result.already_moved)}   nothing to move: #{length(result.nothing_to_move)}",
      "  conflicts (both folders exist, nothing done): #{shown(result.conflicts)}",
      "  failed: #{shown(result.failed)}"
    ]
    |> Enum.join("\n")
  end

  defp count(map), do: map |> Enum.sort() |> Enum.map_join(", ", fn {k, v} -> "#{k} #{v}" end)

  defp shown(list) when length(list) <= 10, do: inspect(list)
  defp shown(list), do: "#{length(list)} (first 10: #{inspect(Enum.take(list, 10))})"
end
