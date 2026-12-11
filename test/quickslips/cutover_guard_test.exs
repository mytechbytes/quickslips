defmodule QuickSlips.CutoverGuardTest do
  # Release 4 ships the cutover switched off. A deploy must never run it by accident: no migration, no boot hook, no
  # supervisor child, no router or controller calls it. Only a person (at a console), the release helpers that print a
  # report or a rehearsal, and the tests do. This reads the source to keep it so; release 5 changes this test on purpose,
  # in the same commit that wires the cutover in.
  use ExUnit.Case, async: true

  @root Path.expand("../..", __DIR__)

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

  test "only the cutover itself and the release helpers name the cutover" do
    allowed = ["lib/quickslips/release.ex"]

    mentions =
      @everything
      |> sources()
      |> Enum.reject(&String.starts_with?(rel(&1), "lib/quickslips/cutover"))
      |> mentioning("Cutover")

    assert mentions -- allowed == []
  end

  test "no migration, boot code, router or controller calls it" do
    boot_and_web =
      sources([
        "priv/repo/**/*.exs",
        "config/**/*.exs",
        "rel/**/*",
        "lib/quickslips/application.ex",
        "lib/quickslips_web/**/*.ex",
        "lib/quickslips_web/**/*.heex"
      ])

    assert mentioning(boot_and_web, "Cutover") == []
  end

  test "the release helpers can only rehearse: they ask for a dry run, and nothing there moves files" do
    release = File.read!(Path.join(@root, "lib/quickslips/release.ex"))

    assert release =~ "Cutover.run(dry_run: true)"
    refute release =~ "dry_run: false"
    refute release =~ "rename_uploads"
  end

  test "the data change is called in one place only, with the flag given by the caller" do
    callers = mentioning(sources(["lib/**/*.ex"]), ~r/Cutover\.Run\.call|Cutover\.run\(/)

    # The facade (`Cutover.run/1` calls `Run.call/1`), the docs in the facade, and the release helper.
    assert Enum.sort(callers) --
             [
               "lib/quickslips/cutover.ex",
               "lib/quickslips/cutover/run.ex",
               "lib/quickslips/release.ex"
             ] == []
  end
end
