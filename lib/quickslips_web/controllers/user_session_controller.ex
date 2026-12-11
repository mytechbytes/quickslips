defmodule QuickSlipsWeb.UserSessionController do
  @moduledoc """
  Logging in with a password or with the link of an e-mail (the forms of the log-in page and of the link page post here),
  and logging out. The accounts, the sessions and the brakes are Dwarpal's (`Dwarpal.Accounts`, `Dwarpal.Auth`); what is
  the site's own is the key of the visitor's address (`QuickSlips.ClientIp`, passed to every call as `ip:`), the Turnstile
  token of the form (`captcha:`), and the count of wrong passwords that decides when the check is asked for
  (`QuickSlips.AuthLimits`).
  """
  use QuickSlipsWeb, :controller

  alias Dwarpal.Accounts
  alias Dwarpal.Auth
  alias QuickSlips.AuthLimits
  alias QuickSlips.ClientIp
  alias QuickSlipsWeb.AuthMessages

  # The link of an e-mail: the token only.
  def create(conn, %{"user" => %{"token" => token} = user_params}) when is_binary(token) do
    case Accounts.login_user_by_magic_link(token) do
      {:ok, {user, revoked_tokens}} ->
        Auth.disconnect_sessions(revoked_tokens)

        conn
        |> put_flash(:info, gettext("Welcome back!"))
        |> Auth.log_in_user(user, user_params)

      {:error, _reason} ->
        conn
        |> put_flash(:error, gettext("The link is invalid or it has expired."))
        |> redirect(to: ~p"/users/log-in")
    end
  end

  # An e-mail address and a password: the one way in that a script can try again and again, so it has brakes. The site's
  # own (`QuickSlips.AuthLimits`) turn a visitor away before the password is looked at when the address of the visitor or
  # the e-mail address has had too many wrong ones in a quarter of an hour; on top of Dwarpal's (a count of tries per
  # minute and the lock of an account after repeated wrong passwords). The check (Turnstile) is asked for through
  # `QuickSlips.TurnstileCaptcha`, only after a few wrong passwords from the same address.
  def create(conn, %{"user" => %{"email" => email, "password" => password} = user_params})
      when is_binary(email) and is_binary(password) do
    ip = ClientIp.key(conn.remote_ip)

    with :ok <- AuthLimits.check_login(ip, email) do
      authenticate(conn, ip, email, password, user_params)
    else
      {:error, {:slow_down, _seconds}} -> refuse(conn, AuthMessages.too_many_logins(), email)
    end
  end

  def create(conn, _params) do
    conn
    |> put_flash(:error, gettext("Invalid email or password"))
    |> redirect(to: ~p"/users/log-in")
  end

  defp authenticate(conn, ip, email, password, user_params) do
    case Accounts.authenticate(email, password, ip: ip, captcha: user_params["turnstile_token"]) do
      {:ok, user} ->
        AuthLimits.clear_login_failures(email)

        conn
        |> put_flash(:info, welcome(user))
        |> Auth.log_in_user(user, user_params)

      {:error, :captcha} ->
        refuse(conn, AuthMessages.check_failed(), email)

      {:error, {:rate_limited, _seconds}} ->
        refuse(conn, AuthMessages.too_many_logins(), email)

      {:error, :locked} ->
        # The account is paused after repeated wrong passwords. The page says so, and for how long, because a person who
        # has typed the password wrongly many times needs to know why the right one is refused now. That is the one place
        # where a log-in tells that an address has an account, and it takes a run of wrong passwords to get there (and
        # the brakes above count them); a wrong password, or an address with no account, always gets the same message.
        refuse(conn, AuthMessages.locked(minutes_left(email)), email)

      {:error, reason} ->
        # A wrong password (or an address with no account) is counted for the address, which is what brings the check.
        if reason == :invalid_credentials, do: AuthLimits.record_login_failure(ip, email)

        refuse(conn, gettext("Invalid email or password"), email)
    end
  end

  # Whole minutes until the pause ends, at least one.
  defp minutes_left(email) do
    with %{locked_until: %DateTime{} = until} <- Accounts.get_user_by_email(email),
         seconds when seconds > 0 <- DateTime.diff(until, DateTime.utc_now()) do
      div(seconds + 59, 60)
    else
      _ -> 1
    end
  end

  # Dwarpal lets an account that has not confirmed its address in with the password (as the site always did): the way
  # to confirm is said in the welcome, and on the settings page the person lands on.
  defp welcome(user) do
    if Accounts.confirmed?(user),
      do: gettext("Welcome back!"),
      else: gettext("Welcome back!") <> " " <> AuthMessages.unconfirmed()
  end

  def delete(conn, params) do
    conn
    |> put_flash(:info, gettext("Logged out successfully."))
    |> Auth.log_out_user(all_devices: params["all"] == "true")
  end

  defp refuse(conn, message, email) do
    conn
    |> put_flash(:error, message)
    |> put_flash(:email, String.slice(email, 0, 160))
    |> redirect(to: ~p"/users/log-in")
  end
end
