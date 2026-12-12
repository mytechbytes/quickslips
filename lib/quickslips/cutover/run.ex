defmodule QuickSlips.Cutover.Run do
  @moduledoc """
  The data change of the cutover, all in one transaction. See `QuickSlips.Cutover.run/1`.

  Every table, column, constraint and index name in the SQL comes from `QuickSlips.Cutover.Tables` (a fixed list);
  the only values that reach a query as data are the old and new ids, and they go in as parameters.
  """
  alias QuickSlips.Cutover.{Report, Tables, Users}
  alias QuickSlips.Repo

  # A lock that cannot be had (somebody still writes) stops the cutover instead of waiting for ever.
  @lock_timeout "15s"

  def call(dry_run?) when is_boolean(dry_run?) do
    case Report.build() do
      %{state: :pending} -> transact(dry_run?)
      %{state: state} -> {:ok, %{state: state, dry_run: dry_run?, changed: false}}
    end
  end

  defp transact(dry_run?) do
    result =
      Repo.transaction(
        fn ->
          result = change()
          if dry_run?, do: Repo.rollback({:dry_run, result}), else: result
        end,
        timeout: :infinity
      )

    case result do
      {:ok, result} -> {:ok, Map.merge(result, %{dry_run: false, changed: true})}
      {:error, {:dry_run, result}} -> {:ok, Map.merge(result, %{dry_run: true, changed: false})}
    end
  end

  defp change do
    Repo.query!("SET LOCAL lock_timeout = '#{@lock_timeout}'")
    Repo.query!("LOCK TABLE #{Enum.join(Tables.locked(), ", ")} IN ACCESS EXCLUSIVE MODE")

    # The report is read again under the lock: what it finds now is what the change works on.
    report = Report.build()

    report.state == :pending or
      fail!("the old tables are not there any more: #{inspect(report.state)}")

    report.blocking == [] or fail!("the preflight found problems: #{inspect(report.blocking)}")

    report.warnings.dwarpal_users_already == 0 or
      fail!("dwarpal_users is not empty: an import would skip people")

    before = counts()
    map = import_users()

    tables =
      for spec <- Tables.owned(), into: %{}, do: {spec.table, remap(spec, before[spec.table])}

    rename_legacy()
    verify!(map)

    %{state: :done, users: map_size(map), tables: tables, legacy: Tables.legacy()}
  end

  ## Users

  defp import_users do
    rows = Users.rows()
    Repo.query!(create_map_table())

    %{imported: imported, skipped: skipped, failed: failed, ids: ids} = Dwarpal.Import.users(rows)

    failed == [] or fail!("Dwarpal refused users: #{inspect(failed)}")
    skipped == 0 or fail!("Dwarpal skipped #{skipped} users that were already there")
    imported == length(rows) or fail!("imported #{imported} of #{length(rows)} users")

    map_size(ids) == length(rows) or
      fail!("the id map has #{map_size(ids)} of #{length(rows)} users")

    ids |> Map.values() |> Enum.uniq() |> length() == length(rows) or
      fail!("two old users became one new user")

    {old, new} = ids |> Enum.sort() |> Enum.unzip()

    Repo.query!(
      "INSERT INTO #{Tables.map_table()} (old_id, new_id) SELECT o, n::uuid FROM unnest($1::bigint[], $2::text[]) AS t(o, n)",
      [old, new]
    )

    ids
  end

  defp create_map_table do
    """
    CREATE TABLE #{Tables.map_table()} (
      old_id bigint PRIMARY KEY,
      new_id uuid NOT NULL UNIQUE,
      inserted_at timestamp(0) NOT NULL DEFAULT (now() AT TIME ZONE 'utc')
    )
    """
  end

  ## One owned table

  defp counts do
    for %{table: table} <- Tables.owned(), into: %{} do
      %{rows: [[rows, owned]]} = Repo.query!("SELECT count(*), count(user_id) FROM #{table}")
      {table, %{rows: rows, owned: owned}}
    end
  end

  defp remap(%{table: table} = spec, before) do
    map = Tables.map_table()

    Repo.query!("ALTER TABLE #{table} ADD COLUMN user_uuid uuid")

    Repo.query!(
      "UPDATE #{table} t SET user_uuid = m.new_id FROM #{map} m WHERE m.old_id = t.user_id"
    )

    left_out =
      scalar("SELECT count(*) FROM #{table} WHERE (user_id IS NULL) <> (user_uuid IS NULL)")

    left_out == 0 or fail!("#{table}: #{left_out} rows have no new owner")

    rewritten = rewrite_paths(spec)

    Repo.query!("ALTER TABLE #{table} DROP COLUMN user_id")
    Repo.query!("ALTER TABLE #{table} RENAME COLUMN user_uuid TO user_id")

    if not spec.nullable?,
      do: Repo.query!("ALTER TABLE #{table} ALTER COLUMN user_id SET NOT NULL")

    Repo.query!(
      "ALTER TABLE #{table} ADD CONSTRAINT #{spec.fk} FOREIGN KEY (user_id) REFERENCES dwarpal_users (id) ON DELETE #{spec.on_delete}"
    )

    for {name, unique?, columns} <- spec.indexes do
      Repo.query!("CREATE #{if unique?, do: "UNIQUE "}INDEX #{name} ON #{table} (#{columns})")
    end

    after_counts = scalar("SELECT count(*) FROM #{table}")
    after_owned = scalar("SELECT count(user_id) FROM #{table}")

    {after_counts, after_owned} == {before.rows, before.owned} or
      fail!(
        "#{table}: #{inspect(before)} rows before, #{after_counts} (#{after_owned} with an owner) after"
      )

    %{rows: after_counts, with_owner: after_owned, paths_rewritten: rewritten}
  end

  # `"<old id>/<file>"` becomes `"<new uuid>/<file>"`, in the rows that have a path. A path of another folder is
  # not guessed at: the preflight refuses it, and so does this, so no file is left behind a wrong path.
  defp rewrite_paths(%{path: nil}), do: 0

  defp rewrite_paths(%{table: table, path: path}) do
    %{num_rows: rewritten} =
      Repo.query!("""
      UPDATE #{table}
      SET #{path} = user_uuid::text || substr(#{path}, position('/' in #{path}))
      WHERE #{path} IS NOT NULL AND user_uuid IS NOT NULL AND split_part(#{path}, '/', 1) = user_id::text
      """)

    stray =
      scalar("""
      SELECT count(*) FROM #{table}
      WHERE #{path} IS NOT NULL AND (user_uuid IS NULL OR split_part(#{path}, '/', 1) <> user_uuid::text)
      """)

    stray == 0 or fail!("#{table}: #{stray} paths do not start with the folder of their owner")
    rewritten
  end

  ## The old tables, and the final checks

  defp rename_legacy do
    for {old, new} <- Tables.legacy(), do: Repo.query!("ALTER TABLE #{old} RENAME TO #{new}")
  end

  # Checks that stand apart from the steps above: the map has every old user once, and every row of every table
  # belongs to a new user with the address of the old owner.
  defp verify!(map) do
    users = scalar("SELECT count(*) FROM legacy_users")
    in_map = scalar("SELECT count(*) FROM #{Tables.map_table()}")

    (users == map_size(map) and in_map == users) or
      fail!("the map has #{in_map} of #{users} users, and Dwarpal returned #{map_size(map)}")

    for %{table: table} <- Tables.owned() do
      wrong =
        scalar("""
        SELECT count(*)
        FROM #{table} t
        JOIN dwarpal_users du ON du.id = t.user_id
        JOIN #{Tables.map_table()} m ON m.new_id = du.id
        JOIN legacy_users lu ON lu.id = m.old_id
        WHERE lu.email <> du.email
        """)

      wrong == 0 or fail!("#{table}: #{wrong} rows belong to a user with another address")
    end

    :ok
  end

  defp scalar(sql) do
    %{rows: [[value]]} = Repo.query!(sql)
    value
  end

  defp fail!(message), do: raise("cutover stopped, nothing was changed: #{message}")
end
