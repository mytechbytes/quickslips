defmodule QuickSlips.SavedEntries.SavedEntry do
  use Ecto.Schema

  schema "saved_entries" do
    field :key, :string
    field :name, :string
    field :data, :map
    belongs_to :user, Dwarpal.Accounts.User, type: :binary_id

    timestamps(type: :utc_datetime)
  end
end
