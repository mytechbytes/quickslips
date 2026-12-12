defmodule QuickSlipsWeb.UserSettingsController do
  @moduledoc """
  The two things of the settings page that cannot be done inside the LiveView: changing the password (it ends every
  session, this one included, so it signs the person in again with a new one), and finishing a change of the address
  with the link sent to the new one.
  """
  use QuickSlipsWeb, :controller

  alias Dwarpal.{Accounts, Auth}
  alias QuickSlips.Auth, as: SiteAuth

  def update_password(conn, %{"user" => user_params} = params) do
    user = SiteAuth.user(conn.assigns.current_scope)

    case Accounts.update_user_password(user, params["current_password"], user_params) do
      {:ok, {user, revoked_tokens}} ->
        Auth.disconnect_sessions(revoked_tokens)

        conn
        |> put_flash(:info, gettext("Password updated successfully!"))
        |> put_session(:user_return_to, ~p"/users/settings")
        |> Auth.log_in_user(user)

      {:error, changeset} ->
        conn
        |> put_flash(
          :error,
          gettext("Could not update the password: %{error}", error: first_error(changeset))
        )
        |> redirect(to: ~p"/users/settings")
    end
  end

  def confirm_email(conn, %{"token" => token}) do
    case Accounts.update_user_email(SiteAuth.user(conn.assigns.current_scope), token) do
      {:ok, _user} ->
        conn
        |> put_flash(:info, gettext("Email changed successfully."))
        |> redirect(to: ~p"/users/settings")

      :error ->
        conn
        |> put_flash(:error, gettext("Email change link is invalid or it has expired."))
        |> redirect(to: ~p"/users/settings")
    end
  end

  defp first_error(changeset) do
    changeset
    |> Ecto.Changeset.traverse_errors(fn {message, _opts} -> message end)
    |> Enum.flat_map(fn {field, messages} -> Enum.map(messages, &"#{field} #{&1}") end)
    |> List.first(gettext("unknown error"))
  end
end
