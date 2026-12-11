defmodule QuickSlips.AccountsFixtures do
  @moduledoc """
  Test helpers for creating users and their scopes. How a user is made lives in `QuickSlips.AuthTestHelpers`, which is
  built on `Dwarpal.TestHelpers`.
  """

  import Ecto.Query

  alias QuickSlips.AuthTestHelpers

  def unique_user_email, do: "user#{System.unique_integer([:positive])}@example.com"

  # Dwarpal asks for 8 characters at least (`config :dwarpal, sign_in: [password: [min_length: 8]]`).
  def valid_user_password, do: "Hello world!"

  def valid_user_attributes(attrs \\ %{}) do
    Enum.into(attrs, %{email: unique_user_email(), password: valid_user_password()})
  end

  def unconfirmed_user_fixture(attrs \\ %{}), do: AuthTestHelpers.unconfirmed_user(attrs)

  def user_fixture(attrs \\ %{}), do: AuthTestHelpers.confirmed_user(attrs)

  # An unconfirmed user with no password, the shape a social login would create.
  def unconfirmed_passwordless_user_fixture do
    profile = Dwarpal.Config.get(:profile)

    QuickSlips.Repo.insert!(%Dwarpal.Accounts.User{
      email: unique_user_email(),
      locale: profile[:default_locale],
      time_zone: profile[:default_time_zone]
    })
  end

  def user_scope_fixture do
    user = user_fixture()
    user_scope_fixture(user)
  end

  def user_scope_fixture(user) do
    AuthTestHelpers.scope_for(user)
  end

  @doc """
  The user with the password of `valid_user_password/0`. A user made by `user_fixture/1` has it already; one who has none
  (a person who signed in with a link or a provider) is given it.
  """
  def set_password(%{hashed_password: hash} = user) when is_binary(hash), do: user

  def set_password(user) do
    {:ok, {user, _revoked_tokens}} =
      Dwarpal.Accounts.update_user_password(user, nil, %{password: valid_user_password()})

    user
  end

  @doc """
  Gives the user a bcrypt hash of `valid_user_password/0`, as an account that came across in the cutover has. Returns
  the hash.
  """
  def use_bcrypt_password(user) do
    hash = Bcrypt.hash_pwd_salt(valid_user_password())

    QuickSlips.Repo.update_all(
      from(u in Dwarpal.Accounts.User, where: u.id == ^user.id),
      set: [hashed_password: hash]
    )

    hash
  end

  @doc "Pauses the password log-in of `user` for `minutes` (as repeated wrong passwords do)."
  def lock_user(user, minutes \\ 10) do
    until = DateTime.add(DateTime.utc_now(:second), minutes * 60, :second)

    QuickSlips.Repo.update_all(
      from(u in Dwarpal.Accounts.User, where: u.id == ^user.id),
      set: [locked_until: until, failed_attempts: 0]
    )

    Dwarpal.Accounts.get_user!(user.id)
  end

  def extract_user_token(fun), do: Dwarpal.TestHelpers.extract_user_token(fun)

  @doc "A sign-in link token for `user`, as `{emailed_token, stored_token}`."
  def generate_user_magic_link_token(user) do
    {encoded_token, user_token} =
      Dwarpal.Accounts.UserToken.build_email_token(user, "magic_link", user.email)

    QuickSlips.Repo.insert!(user_token)
    {encoded_token, user_token.token}
  end

  @doc "Moves the time of a stored token, to try the expiry of a link or a session."
  def offset_user_token(token, amount_to_add, unit) do
    dt = DateTime.add(DateTime.utc_now(:second), amount_to_add, unit)

    QuickSlips.Repo.update_all(
      from(ut in Dwarpal.Accounts.UserToken, where: ut.token == ^token),
      set: [inserted_at: dt]
    )
  end
end
