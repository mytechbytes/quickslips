defmodule QuickSlips.Admins do
  @moduledoc """
  Who may open the admin pages: the people whose address is in `ADMIN_EMAILS` (`config :quickslips, :admin_emails`, in
  lower case) and whose account is confirmed. They hold the Dwarpal platform role `platform_admin`, which the admin
  pages check through `QuickSlips.Auth.admin?/1`.

  `grant/1` gives the role; `QuickSlips.Release.grant_admins/0` calls it after every migration, so the list in the
  environment is what decides, at every start. It is safe to repeat. An address with no account yet, or with an account
  that was never confirmed, gets nothing (anyone can register an address that is not theirs, and a password sign-in does
  not ask for the confirmation): it is reported, and the next start gives it the role once the account is confirmed.

  Taking an address out of `ADMIN_EMAILS` does not take the role away: it is stored on the account. To revoke it, use
  `Dwarpal.Platform.revoke/2` from a console.
  """
  require Logger

  @role "platform_admin"

  @doc "The role the addresses get."
  def role, do: @role

  @doc "The addresses of `ADMIN_EMAILS`, in lower case."
  def emails, do: Application.get_env(:quickslips, :admin_emails, [])

  @doc """
  Gives the role to each confirmed account among `emails`. Returns one entry per address:
  `{email, :granted | :already | :unconfirmed | :no_account}`.
  """
  def grant(emails \\ emails()) do
    for email <- emails do
      {email, grant_one(email)}
    end
  end

  defp grant_one(email) do
    case Dwarpal.Accounts.get_user_by_email(email) do
      nil ->
        Logger.info("ADMIN_EMAILS: #{email} has no account yet, no admin role given")
        :no_account

      %{confirmed_at: nil} ->
        Logger.warning("ADMIN_EMAILS: #{email} is not confirmed, no admin role given")
        :unconfirmed

      %{platform_roles: roles} = user ->
        if @role in roles do
          :already
        else
          {:ok, _user} = Dwarpal.Platform.grant(user, @role)
          Logger.info("ADMIN_EMAILS: #{email} is now a platform admin")
          :granted
        end
    end
  end
end
