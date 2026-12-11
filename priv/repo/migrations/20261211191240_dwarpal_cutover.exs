defmodule QuickSlips.Repo.Migrations.DwarpalCutover do
  use Ecto.Migration

  # The move of the accounts to Dwarpal: the users are imported, every table that has an owner is pointed at the new
  # (UUID) ids, the stored upload paths are rewritten, and the old user tables are renamed. All of it is in
  # `QuickSlips.Cutover.run/1`, in one transaction, and this migration does nothing else. The upload folders are
  # renamed afterwards, by `QuickSlips.Release.cutover_finish/0` (files cannot be rolled back).
  #
  # It cannot be undone by `down`: restore the dump taken before the window, then start the previous image.

  def up do
    # `mix ecto.migrate` and the release's `migrate` start only the repo; the import checks every user the way a
    # sign-up does, so Dwarpal's configuration has to be loaded.
    {:ok, _apps} = Application.ensure_all_started(:dwarpal)

    {:ok, _result} = QuickSlips.Cutover.run(dry_run: false)
  end

  def down do
    raise Ecto.MigrationError,
      message: "the Dwarpal cutover cannot be undone: restore the dump taken before it"
  end
end
