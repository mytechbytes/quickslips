defmodule QuickSlips.Cutover.Tables do
  @moduledoc """
  The tables the cutover changes, written out once. Every table, column, constraint and index name that
  `QuickSlips.Cutover` puts into SQL comes from this list (fixed in the code), never from data.

  The definitions are the ones of the migrations of QuickSlips (`priv/repo/migrations`): the same constraint names,
  the same index names and the same `on_delete`, so that the tables look the same after the cutover, with a `uuid`
  `user_id` that points at `dwarpal_users`.
  """

  @doc """
  The tables that have a `user_id` of their own, and what the cutover must keep of each:

    * `:nullable?` - the column may be empty (a business with no user, a message from a visitor);
    * `:on_delete` - the action of the foreign key, in SQL;
    * `:fk` - the name of the foreign key constraint;
    * `:indexes` - the indexes that contain `user_id` (they go with the old column, so they are made again), as
      `{name, unique?, columns}`;
    * `:path` - the column that stores an upload path that starts with the user id, or `nil`.
  """
  def owned do
    [
      %{
        table: "businesses",
        nullable?: true,
        on_delete: "CASCADE",
        fk: "businesses_user_id_fkey",
        indexes: [{"businesses_user_id_index", false, "user_id"}],
        path: "logo_path"
      },
      %{
        table: "documents",
        nullable?: false,
        on_delete: "CASCADE",
        fk: "documents_user_id_fkey",
        indexes: [{"documents_user_id_inserted_at_index", false, "user_id, inserted_at"}],
        path: nil
      },
      %{
        table: "signatures",
        nullable?: false,
        on_delete: "CASCADE",
        fk: "signatures_user_id_fkey",
        indexes: [{"signatures_user_id_lower_name_index", true, "user_id, lower(name)"}],
        path: "path"
      },
      %{
        table: "stamps",
        nullable?: false,
        on_delete: "CASCADE",
        fk: "stamps_user_id_fkey",
        indexes: [{"stamps_user_id_lower_name_index", true, "user_id, lower(name)"}],
        path: "path"
      },
      %{
        table: "saved_entries",
        nullable?: false,
        on_delete: "CASCADE",
        fk: "saved_entries_user_id_fkey",
        indexes: [
          {"saved_entries_user_id_key_lower_name_index", true, "user_id, key, lower(name)"}
        ],
        path: nil
      },
      %{
        table: "contact_messages",
        nullable?: true,
        on_delete: "SET NULL",
        fk: "contact_messages_user_id_fkey",
        indexes: [{"contact_messages_user_id_index", false, "user_id"}],
        path: nil
      }
    ]
  end

  @doc "The names of the owned tables."
  def owned_names, do: Enum.map(owned(), & &1.table)

  @doc "The old user tables, and the names they get when the cutover is done."
  def legacy, do: [{"users", "legacy_users"}, {"users_tokens", "legacy_users_tokens"}]

  @doc "Every table the cutover locks (the old user tables and the owned tables)."
  def locked, do: Enum.map(legacy(), &elem(&1, 0)) ++ owned_names()

  @doc "The table that keeps which old id became which new id."
  def map_table, do: "cutover_user_map"
end
