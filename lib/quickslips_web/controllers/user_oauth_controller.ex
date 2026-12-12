defmodule QuickSlipsWeb.UserOAuthController do
  @moduledoc """
  "Continue with Google" and "Continue with Microsoft": the visitor is sent to the provider, and comes back to
  `/auth/<provider>/callback`. Dwarpal does the talking with the provider and decides who the person is
  (`Dwarpal.OAuth`: an account is matched on the provider's own id, never on the address; an address the provider does
  not vouch for does not sign anybody in to an existing account, it asks them to log in to it first and links the
  provider then). This controller only turns the answer into a redirect, a message and a session.

  A provider that is not switched on (no keys, see `config/runtime.exs`) or does not exist is a 404, so nobody lands on
  an error page of the provider's.
  """
  use QuickSlipsWeb, :controller

  alias Dwarpal.{Accounts, Auth, OAuth}

  def request(conn, %{"provider" => provider} = params) do
    intent = if params["intent"] == "link", do: :link, else: :sign_in

    with :ok <- check_signed_in_for_link(conn, intent),
         {:ok, conn, url} <-
           OAuth.authorize(conn, provider, callback_url(provider), intent: intent) do
      redirect(conn, external: url)
    else
      {:error, :provider_disabled} -> unknown_provider(conn)
      {:error, reason} -> failure(conn, reason)
    end
  end

  def callback(conn, %{"provider" => provider} = params) do
    case OAuth.callback(conn, provider, params, callback_url(provider)) do
      {conn, {:signed_in, user, status}} ->
        maybe_send_confirmation(user, status)

        conn
        |> put_flash(:info, gettext("Welcome!"))
        |> Auth.log_in_user(user, %{"remember_me" => "true"})

      {conn, {:needs_link, email}} ->
        conn
        |> put_flash(
          :info,
          gettext(
            "An account for %{email} already exists. Log in to it and your account will be linked.",
            email: email
          )
        )
        |> put_flash(:email, email)
        |> redirect(to: ~p"/users/log-in")

      {conn, {:linked, linked}} ->
        conn
        |> put_flash(:info, linked_message(linked))
        |> redirect(to: ~p"/users/settings")

      {conn, {:error, :provider_disabled}} ->
        unknown_provider(conn)

      {conn, {:error, reason}} ->
        failure(conn, reason)
    end
  end

  defp check_signed_in_for_link(_conn, :sign_in), do: :ok

  defp check_signed_in_for_link(conn, :link) do
    if QuickSlips.Auth.signed_in?(conn.assigns[:current_scope]),
      do: :ok,
      else: {:error, :not_signed_in}
  end

  # An account that a provider created, with an address the provider did not vouch for, gets the usual confirmation
  # e-mail.
  defp maybe_send_confirmation(user, :created) do
    unless Accounts.confirmed?(user) do
      Accounts.deliver_user_confirmation_instructions(user, &url(~p"/users/confirm/#{&1}"))
    end

    :ok
  end

  defp maybe_send_confirmation(_user, _status), do: :ok

  defp failure(conn, reason) do
    destination =
      if QuickSlips.Auth.signed_in?(conn.assigns[:current_scope]),
        do: ~p"/users/settings",
        else: ~p"/users/log-in"

    conn
    |> put_flash(:error, message(reason))
    |> redirect(to: destination)
  end

  defp unknown_provider(conn) do
    conn
    |> put_status(:not_found)
    |> text("Unknown login provider")
    |> halt()
  end

  # One message per case, each written out, so that Gettext can find them.
  defp message(:not_signed_in), do: gettext("Log in first to link an account.")

  defp message(:no_email),
    do: gettext("The provider did not share an email address, so we cannot create an account.")

  defp message(:identity_taken), do: gettext("That account is already linked to another user.")

  defp message(:already_linked),
    do: gettext("You already linked an account from that provider.")

  defp message(:invalid_session),
    do: gettext("The sign-in took too long or was started elsewhere. Please try again.")

  defp message(_other),
    do: gettext("We could not sign you in with that provider. Please try again.")

  defp linked_message(:microsoft), do: gettext("Microsoft account linked.")
  defp linked_message(:google), do: gettext("Google account linked.")
  defp linked_message(_other), do: gettext("Account linked.")

  defp callback_url(provider), do: url(~p"/auth/#{provider}/callback")
end
