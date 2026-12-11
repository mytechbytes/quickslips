defmodule QuickSlips.Release do
  @moduledoc """
  Used for executing DB release tasks when run in production without Mix
  installed.
  """
  @app :quickslips

  def migrate do
    load_app()

    for repo <- repos() do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end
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
