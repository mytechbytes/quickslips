defmodule QuickSlips.AuthTestHelpers do
  @moduledoc """
  The one place of the tests that knows how a user is made, how a scope is built and how a test connection is logged in.

  `QuickSlips.AccountsFixtures` (`user_fixture/1`, `user_scope_fixture/0,1`) and `QuickSlipsWeb.ConnCase`
  (`register_and_log_in_user/1`, `log_in_user/3`) stay the entry points of the tests, and call these functions, which
  are built on `Dwarpal.TestHelpers`. When the site moves to another sign-in library, this is the file that changes.
  """

  alias QuickSlips.{AccountsFixtures, Auth}

  @doc "A registered user that has not confirmed the address."
  def unconfirmed_user(attrs \\ %{}),
    do: attrs |> AccountsFixtures.valid_user_attributes() |> Dwarpal.TestHelpers.user_fixture()

  @doc "A registered, confirmed user (the address is marked as verified)."
  def confirmed_user(attrs \\ %{}),
    do:
      attrs
      |> AccountsFixtures.valid_user_attributes()
      |> Dwarpal.TestHelpers.confirmed_user_fixture()

  @doc "The id that owns the rows of a user, or of a scope or conn-like `%{user: user}` (`nil` for nobody)."
  def owner_id(%{user: _} = scope), do: Auth.user_id(scope)
  def owner_id(%{id: id}), do: id
  def owner_id(nil), do: nil

  @doc "The folder of a user's (or scope's) uploads inside the uploads folder."
  def owner_dir(user_or_scope), do: QuickSlips.Uploads.owner_dir(owner_id(user_or_scope))

  @doc """
  The scope of `user`, as the site builds it for a request (`nil` is a visitor who is not signed in). The user is read
  from the database again, as a request does, so what changed since the struct was made (a platform role, a locked
  account) is in the scope.
  """
  def scope_for(nil), do: Auth.scope_for(nil)
  def scope_for(%{id: id}), do: id |> Dwarpal.Accounts.get_user!() |> Auth.scope_for()

  @doc "Logs `user` in to a test connection: a session with the token of a new login."
  def log_in(conn, user, opts \\ []), do: Dwarpal.TestHelpers.log_in_user(conn, user, opts)
end
