defmodule QuickSlipsWeb.UserLive.Confirmation do
  @moduledoc """
  The page the link of the "confirm your account" e-mail opens. Confirming needs a click, so a mail scanner that opens
  links cannot use up the link. It is open to anybody who has the link, signed in or not.
  """
  use QuickSlipsWeb, :live_view

  alias Dwarpal.Accounts

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} locale={@locale}>
      <.auth_card
        title={gettext("Confirm your account")}
        subtitle={gettext("One click, and your email address is confirmed.")}
        icon="hero-shield-check"
      >
        <.button
          id="confirm_button"
          phx-click="confirm"
          phx-disable-with={gettext("Confirming...")}
          block
        >
          {gettext("Confirm my account")}
        </.button>
      </.auth_card>
    </Layouts.app>
    """
  end

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    {:ok, assign(socket, token: token, page_title: gettext("Confirm your account"))}
  end

  @impl true
  def handle_event("confirm", _params, socket) do
    # Being signed in as the account keeps its provider identities (`Dwarpal.Accounts.confirm_user/2`).
    signed_in_user = QuickSlips.Auth.user(socket.assigns.current_scope)

    case Accounts.confirm_user(socket.assigns.token, signed_in_user: signed_in_user) do
      {:ok, _user} ->
        {:noreply,
         socket
         |> put_flash(:info, gettext("Your account was confirmed."))
         |> push_navigate(to: ~p"/users/log-in")}

      :error ->
        {:noreply,
         socket
         |> put_flash(:error, gettext("The confirmation link is invalid or it has expired."))
         |> redirect(to: ~p"/")}
    end
  end
end
