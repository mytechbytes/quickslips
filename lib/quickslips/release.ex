defmodule QuickSlips.Release do
  @moduledoc """
  Used for executing DB release tasks when run in production without Mix
  installed.
  """
  require Logger

  @app :quickslips

  @doc """
  Everything a deploy does to the database, in this order: the migrations (the first start after the move to Dwarpal
  includes the cutover, `priv/repo/migrations/*_dwarpal_cutover.exs`), then `cutover_finish/0` (the upload folders),
  then `grant_admins/0`. Both of the last two are safe to run again.
  """
  def migrate do
    load_app()

    for repo <- repos() do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &migrate_and_finish/1)
    end

    :ok
  end

  defp migrate_and_finish(repo) do
    {:ok, _apps} = Application.ensure_all_started(:dwarpal)
    Ecto.Migrator.run(repo, :up, all: true)
    finish_cutover()
    grant_admin_role()
  end

  def rollback(repo, version) do
    load_app()
    {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :down, to: version))
  end

  @doc """
  The preflight of the cutover to Dwarpal: counts and problems, read only. Safe on production.

      bin/quickslips eval "QuickSlips.Release.cutover_report()"
  """
  def cutover_report do
    with_cutover(fn -> QuickSlips.Cutover.report() |> QuickSlips.Cutover.print() end)
  end

  @doc """
  The cutover as a rehearsal: everything is done and rolled back, and the result is printed. Run it on a restored
  copy of the production database, never on production (it locks the user tables).

      bin/quickslips eval "QuickSlips.Release.cutover_dry_run()"
  """
  def cutover_dry_run do
    with_cutover(fn ->
      {:ok, result} = QuickSlips.Cutover.run(dry_run: true)
      QuickSlips.Cutover.print(result)
    end)
  end

  @doc """
  The part of the cutover that is not in the database: the upload folders of the users are renamed from the old id to
  the new one (`<root>/<old id>` to `<root>/<new uuid>`), using the map the migration saved. Never overwrites or deletes:
  a folder whose new name is taken is reported and left alone. Safe to run again, and it does nothing when the map is
  empty (a database that never had the old ids, like a new one).

      bin/quickslips eval "QuickSlips.Release.cutover_finish()"
  """
  def cutover_finish do
    with_cutover(&finish_cutover/0)
  end

  defp finish_cutover do
    case QuickSlips.Cutover.user_map() do
      map when map_size(map) == 0 ->
        :ok

      map ->
        result = QuickSlips.Cutover.rename_uploads(map, dry_run: false)
        QuickSlips.Cutover.print(result)

        if result.conflicts != [] or result.failed != [] do
          Logger.warning(
            "cutover: some upload folders were not renamed, see the list above (conflicts: " <>
              "#{inspect(result.conflicts)}, failed: #{inspect(result.failed)})"
          )
        end

        :ok
    end
  end

  @doc """
  Gives the platform role of the admin pages to every confirmed account whose address is in `ADMIN_EMAILS`
  (`QuickSlips.Admins`). Safe to run again; an address with no account yet is reported and skipped.

      bin/quickslips eval "QuickSlips.Release.grant_admins()"
  """
  def grant_admins do
    with_cutover(&grant_admin_role/0)
  end

  defp grant_admin_role do
    for {email, outcome} <- QuickSlips.Admins.grant() do
      IO.puts("admin #{email}: #{outcome}")
    end

    :ok
  end

  # The cutover needs the repo and Dwarpal's config (its import checks the rows the way a sign-up does).
  defp with_cutover(fun) do
    load_app()

    for repo <- repos() do
      {:ok, _, _} =
        Ecto.Migrator.with_repo(repo, fn _repo ->
          {:ok, _} = Application.ensure_all_started(:dwarpal)
          fun.()
        end)
    end

    :ok
  end

  defp repos do
    Application.fetch_env!(@app, :ecto_repos)
  end

  defp load_app do
    # Many platforms require SSL when connecting to the database
    Application.ensure_all_started(:ssl)
    Application.ensure_loaded(@app)
  end
end
