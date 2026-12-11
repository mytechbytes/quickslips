defmodule QuickSlips.AuthTestHelpers do
  @moduledoc """
  The one place of the tests that knows how a user is made, how a scope is built and how a test connection is logged in.

  `QuickSlips.AccountsFixtures` (`user_fixture/1`, `user_scope_fixture/0,1`) and `QuickSlipsWeb.ConnCase`
  (`register_and_log_in_user/1`, `log_in_user/3`) stay the entry points of the tests, and call these functions. When the
  site moves to another sign-in library, this is the file that changes.
  """

  import Plug.Conn

  alias QuickSlips.{Accounts, AccountsFixtures, Auth}

  @doc "A registered user that has not confirmed the address."
  def unconfirmed_user(attrs \\ %{}) do
    {:ok, user} =
      attrs
      |> AccountsFixtures.valid_user_attributes()
      |> Accounts.register_user()

    user
  end

  @doc """
  A registered, confirmed user. A user registered with a password cannot be confirmed through a bare magic link (see
  `Accounts.login_user_by_magic_link/1`), so it is confirmed directly.
  """
  def confirmed_user(attrs \\ %{}) do
    attrs
    |> unconfirmed_user()
    |> Accounts.User.confirm_changeset()
    |> QuickSlips.Repo.update!()
  end

  @doc "The id that owns the rows of a user, or of a scope or conn-like `%{user: user}` (`nil` for nobody)."
  def owner_id(%{user: _} = scope), do: Auth.user_id(scope)
  def owner_id(%{id: id}), do: id
  def owner_id(nil), do: nil

  @doc "The folder of a user's (or scope's) uploads inside the uploads folder."
  def owner_dir(user_or_scope), do: QuickSlips.Uploads.owner_dir(owner_id(user_or_scope))

  @doc "The scope of `user`, as the site builds it for a request (`nil` is a visitor who is not signed in)."
  def scope_for(user), do: Auth.scope_for(user)

  @doc """
  Logs `user` in to a test connection: a session with the token of a new login. Option `:token_authenticated_at` sets
  when the login happened (to try the sudo mode).
  """
  def log_in(conn, user, opts \\ []) do
    token = Accounts.generate_user_session_token(user)

    maybe_set_token_authenticated_at(token, opts[:token_authenticated_at])

    conn
    |> Phoenix.ConnTest.init_test_session(%{})
    |> put_session(:user_token, token)
  end

  defp maybe_set_token_authenticated_at(_token, nil), do: nil

  defp maybe_set_token_authenticated_at(token, authenticated_at),
    do: AccountsFixtures.override_token_authenticated_at(token, authenticated_at)
end
