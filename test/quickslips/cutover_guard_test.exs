defmodule QuickSlips.CutoverGuardTest do
  # The cutover (`QuickSlips.Cutover`) changes the whole user data of the site and cannot be undone by deploying the old
  # image. It runs in exactly one place, a migration that says nothing else, so that it happens once, in the first start
  # after the move to Dwarpal, inside the window the owner has announced. No boot hook, supervisor child, router,
  # controller, config or other migration may call it, and the release helpers may only rehearse it, rename folders
  # after it, or print its report. This reads the source to keep it so.
  use ExUnit.Case, async: true

  @root Path.expand("../..", __DIR__)
  @migration "priv/repo/migrations/*_dwarpal_cutover.exs"

  defp sources(patterns) do
    patterns
    |> Enum.flat_map(&Path.wildcard(Path.join(@root, &1)))
    |> Enum.filter(&File.regular?/1)
    |> Enum.sort()
  end

  defp rel(path), do: Path.relative_to(path, @root)

  defp mentioning(files, pattern) do
    for file <- files, File.read!(file) =~ pattern, do: rel(file)
  end

  @everything [
    "lib/**/*.ex",
    "lib/**/*.heex",
    "priv/repo/**/*.exs",
    "config/**/*.exs",
    "rel/**/*",
    "mix.exs"
  ]

  test "there is one cutover migration" do
    assert [_one] = sources([@migration])
  end

  test "only the cutover itself, the release helpers and the cutover migration name the cutover" do
    [migration] = sources([@migration]) |> Enum.map(&rel/1)
    allowed = ["lib/quickslips/release.ex", migration]

    mentions =
      @everything
      |> sources()
      |> Enum.reject(&String.starts_with?(rel(&1), "lib/quickslips/cutover"))
      |> mentioning("Cutover")

    assert Enum.sort(mentions) == Enum.sort(allowed)
  end

  test "no other migration, boot code, config, router or controller calls it" do
    boot_and_web =
      sources([
        "priv/repo/**/*.exs",
        "config/**/*.exs",
        "rel/**/*",
        "lib/quickslips/application.ex",
        "lib/quickslips_web/**/*.ex",
        "lib/quickslips_web/**/*.heex"
      ])
      |> Enum.reject(&(&1 in sources([@migration])))

    assert mentioning(boot_and_web, "Cutover") == []
  end

  test "the migration calls the data change once, for real, and does nothing else with the cutover" do
    [migration] = sources([@migration])
    source = File.read!(migration)

    assert length(Regex.scan(~r/Cutover\.run\(/, source)) == 1
    refute source =~ ~r/Cutover\.(?!run\()[a-z_]+\(/
    assert source =~ "QuickSlips.Cutover.run(dry_run: false)"
    refute source =~ "rename_uploads"
    refute source =~ "dry_run: true"
  end

  test "the release helpers: a rehearsal that is a dry run, and the folders renamed only for real after it" do
    release = File.read!(Path.join(@root, "lib/quickslips/release.ex"))

    assert release =~ "Cutover.run(dry_run: true)"
    refute release =~ "Cutover.run(dry_run: false)"
    # The folders are renamed in one place (`cutover_finish/0`), from the map the migration saved.
    assert length(Regex.scan(~r/rename_uploads\(/, release)) == 1
    assert release =~ "rename_uploads(map, dry_run: false)"
  end

  test "the data change is called in one place per kind, with the flag given by the caller" do
    callers =
      mentioning(sources(["lib/**/*.ex", @migration]), ~r/Cutover\.Run\.call|Cutover\.run\(/)

    [migration] = sources([@migration]) |> Enum.map(&rel/1)

    # The facade (`Cutover.run/1` calls `Run.call/1`), the docs in the facade, the release helper (the rehearsal) and
    # the migration.
    assert Enum.sort(callers) --
             Enum.sort([
               "lib/quickslips/cutover.ex",
               "lib/quickslips/cutover/run.ex",
               "lib/quickslips/release.ex",
               migration
             ]) == []
  end
end
