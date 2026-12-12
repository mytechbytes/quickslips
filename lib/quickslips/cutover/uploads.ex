defmodule QuickSlips.Cutover.Uploads do
  @moduledoc """
  The folders of the uploads, renamed from the old id to the new one. See `QuickSlips.Cutover.rename_uploads/2`.

  Nothing here overwrites or deletes: a folder is moved only when the target does not exist, and a case that is not
  clear (both folders exist) is reported and left alone.
  """

  def call(map, dry_run?, root) do
    results =
      for {old, new} <- Enum.sort(map), do: one(root, to_string(old), to_string(new), dry_run?)

    %{
      dry_run: dry_run?,
      root: root,
      moved: names(results, :moved),
      would_move: names(results, :would_move),
      already_moved: names(results, :already_moved),
      nothing_to_move: names(results, :nothing),
      conflicts: names(results, :conflict),
      failed: for({old, {:failed, reason}} <- results, do: {old, reason})
    }
  end

  defp one(root, old, new, dry_run?) do
    from = Path.join(root, old)
    to = Path.join(root, new)

    cond do
      File.dir?(from) and File.exists?(to) -> {old, :conflict}
      File.dir?(from) and dry_run? -> {old, :would_move}
      File.dir?(from) -> move(old, from, to)
      File.dir?(to) -> {old, :already_moved}
      true -> {old, :nothing}
    end
  end

  defp move(old, from, to) do
    case File.rename(from, to) do
      :ok -> {old, :moved}
      {:error, reason} -> {old, {:failed, reason}}
    end
  end

  defp names(results, kind), do: for({old, ^kind} <- results, do: old)
end
