defmodule QuickSlips.Cutover.Report do
  @moduledoc """
  The preflight of the cutover: only reads (SELECT, and a dry run of `Dwarpal.Import.users/2`, which writes nothing), so
  it is safe on production at any time. See `QuickSlips.Cutover.report/0`.
  """
  alias QuickSlips.Cutover.{Tables, Users}
  alias QuickSlips.{Repo, Uploads}

  # What stops the cutover (`blocking`) and what the owner should know before it (`warnings`).
  @blocking [
    :case_collisions,
    :import_refusals,
    :non_bcrypt_hashes,
    :orphan_rows,
    :paths_without_owner
  ]

  def build do
    case state() do
      :pending -> pending()
      other -> %{state: other}
    end
  end

  # `pending`: the old tables are there. `done`: the cutover has been run (`users` is gone, `legacy_users` is there).
  #
  # The names are looked up on the search path, and the first schema that has one wins. That decides the case where both
  # a `users` and a `legacy_users` can be seen (the tests keep the old tables in a schema of their own, in front of
  # `public`): the one that comes first on the path is the one in use.
  def state do
    case {rank("users"), rank("legacy_users")} do
      {nil, nil} -> :unknown
      {_users, nil} -> :pending
      {nil, _legacy} -> :done
      {users, legacy} when users < legacy -> :pending
      {users, legacy} when legacy < users -> :done
      _same -> :unknown
    end
  end

  # Where on the search path the schema of the table is (1 is the first), or `nil` when the table cannot be seen.
  defp rank(table) do
    scalar("""
    SELECT (
      SELECT array_position(current_schemas(false), n.nspname::name)
      FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
      WHERE c.oid = to_regclass('#{table}')
    )
    """)
  end

  defp pending do
    ids = scalar_list("SELECT id FROM users ORDER BY id")
    paths = stored_paths()

    anomalies = %{
      case_collisions: case_collisions(),
      import_refusals: import_refusals(),
      non_bcrypt_hashes: non_bcrypt_hashes(),
      orphan_rows: orphan_rows(),
      paths_without_owner: paths_without_owner()
    }

    warnings = %{
      microsoft_users: scalar("SELECT count(*) FROM users WHERE microsoft_uid IS NOT NULL"),
      dwarpal_users_already: scalar("SELECT count(*) FROM dwarpal_users"),
      uploads: uploads(ids, paths)
    }

    %{
      state: :pending,
      users: users(),
      owned: Map.new(Tables.owned_names(), &{&1, scalar("SELECT count(*) FROM #{&1}")}),
      without_user: without_user(),
      anomalies: anomalies,
      warnings: warnings,
      blocking: for(key <- @blocking, present?(Map.fetch!(anomalies, key)), do: key)
    }
  end

  defp users do
    %{
      total: scalar("SELECT count(*) FROM users"),
      with_password: scalar("SELECT count(*) FROM users WHERE hashed_password IS NOT NULL"),
      unconfirmed: scalar("SELECT count(*) FROM users WHERE confirmed_at IS NULL"),
      with_google: scalar("SELECT count(*) FROM users WHERE google_uid IS NOT NULL"),
      with_microsoft: scalar("SELECT count(*) FROM users WHERE microsoft_uid IS NOT NULL")
    }
  end

  defp without_user do
    for %{nullable?: true, table: table} <- Tables.owned(), into: %{} do
      {table, scalar("SELECT count(*) FROM #{table} WHERE user_id IS NULL")}
    end
  end

  ## Anomalies

  # Addresses that differ only by case. The column is case-insensitive and unique, so this is empty unless the table was
  # changed by hand; the new table is case-insensitive too, so two of them would become one account.
  defp case_collisions do
    %{rows: rows} =
      Repo.query!("""
      SELECT array_agg(id ORDER BY id) FROM users GROUP BY lower(email) HAVING count(*) > 1
      """)

    Enum.map(rows, fn [ids] -> ids end)
  end

  # What Dwarpal itself would refuse, asked of Dwarpal: a dry run writes nothing.
  defp import_refusals do
    %{failed: failed} = Dwarpal.Import.users(Users.rows(), dry_run: true)
    Enum.map(failed, &%{id: &1.external_id, reason: &1.reason})
  end

  defp non_bcrypt_hashes do
    scalar_list("""
    SELECT id FROM users
    WHERE hashed_password IS NOT NULL AND hashed_password !~ '^\\$2[aby]\\$'
    ORDER BY id
    """)
  end

  # Rows that name a user who is not there. The foreign keys forbid it; this says so if they were ever off.
  defp orphan_rows do
    for %{table: table} <- Tables.owned(),
        count =
          scalar("""
          SELECT count(*) FROM #{table} t
          WHERE t.user_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM users u WHERE u.id = t.user_id)
          """),
        count > 0,
        into: %{},
        do: {table, count}
  end

  # A stored path must start with the id of the row's own user (`"12/ab.png"`), or the folder rename cannot follow it.
  defp paths_without_owner do
    for %{table: table, path: path} when is_binary(path) <- Tables.owned(),
        count =
          scalar("""
          SELECT count(*) FROM #{table}
          WHERE #{path} IS NOT NULL
            AND (user_id IS NULL OR split_part(#{path}, '/', 1) <> user_id::text)
          """),
        count > 0,
        into: %{},
        do: {table, count}
  end

  ## Uploads

  defp stored_paths do
    for %{table: table, path: path} when is_binary(path) <- Tables.owned(),
        value <- scalar_list("SELECT #{path} FROM #{table} WHERE #{path} IS NOT NULL"),
        into: MapSet.new(),
        do: value
  end

  defp uploads(user_ids, paths) do
    root = Uploads.root()
    known_folders = MapSet.new(user_ids, &Integer.to_string/1)
    entries = list(root)

    folders = Enum.filter(entries, &File.dir?(Path.join(root, &1)))

    on_disk =
      for folder <- folders,
          file <- list(Path.join(root, folder)),
          into: MapSet.new(),
          do: "#{folder}/#{file}"

    %{
      folders_without_user: Enum.reject(folders, &MapSet.member?(known_folders, &1)),
      missing_files: paths |> Enum.reject(&File.regular?(Uploads.path(&1))) |> Enum.sort(),
      unreferenced_files: on_disk |> MapSet.difference(paths) |> Enum.sort()
    }
  end

  defp list(directory) do
    case File.ls(directory) do
      {:ok, names} -> Enum.sort(names)
      {:error, _} -> []
    end
  end

  ## Helpers

  defp present?(value) when is_map(value), do: map_size(value) > 0
  defp present?(value) when is_list(value), do: value != []

  defp scalar(sql) do
    %{rows: [[value]]} = Repo.query!(sql)
    value
  end

  defp scalar_list(sql) do
    %{rows: rows} = Repo.query!(sql)
    Enum.map(rows, fn [value] -> value end)
  end
end
