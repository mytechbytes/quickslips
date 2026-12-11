defmodule QuickSlipsWeb.UserLive.ResetPassword do
  @moduledoc """
  The page the link of the "reset your password" e-mail opens: a new password, twice. A password that was set this way
  ends every session of the account (Dwarpal does it, and lifts a pause after wrong passwords), so the person logs in
  again with the new one.

  A link that is not good (wrong, used, or older than its time) sends the person to ask for a new one.
  """
  use QuickSlipsWeb, :live_view

  alias Dwarpal.Accounts

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} locale={@locale}>
      <.auth_card
        title={gettext("Choose a new password")}
        subtitle={@email}
        icon="hero-lock-closed"
      >
        <.form
          for={@form}
          id="reset_password_form"
          phx-submit="reset_password"
          phx-change="validate"
        >
          <.input
            field={@form[:password]}
            type="password"
            label={gettext("New password")}
            autocomplete="new-password"
            spellcheck="false"
            required
            help={gettext("At least 8 characters.")}
            phx-mounted={JS.focus()}
          />
          <.input
            field={@form[:password_confirmation]}
            type="password"
            label={gettext("Confirm new password")}
            autocomplete="new-password"
            spellcheck="false"
            required
          />
          <div class="pt-2">
            <.button phx-disable-with={gettext("Saving...")} block>
              {gettext("Save new password")}
            </.button>
          </div>
        </.form>
      </.auth_card>
    </Layouts.app>
    """
  end

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    if user = Accounts.get_user_by_reset_password_token(token) do
      {:ok,
       socket
       |> assign(:user, user)
       |> assign(:email, user.email)
       |> assign(:page_title, gettext("Choose a new password"))
       |> assign(:form, to_form(Accounts.change_user_password(user), as: "user"))}
    else
      {:ok,
       socket
       |> put_flash(
         :error,
         gettext("The reset link is invalid or it has expired. Ask for a new one.")
       )
       |> push_navigate(to: ~p"/users/reset-password")}
    end
  end

  @impl true
  def handle_event("validate", %{"user" => user_params}, socket) do
    changeset =
      socket.assigns.user
      |> Accounts.change_user_password(user_params)
      |> Map.put(:action, :validate)

    {:noreply, assign(socket, :form, to_form(changeset, as: "user"))}
  end

  def handle_event("reset_password", %{"user" => user_params}, socket) do
    case Accounts.reset_user_password(socket.assigns.user, user_params) do
      {:ok, _user} ->
        {:noreply,
         socket
         |> put_flash(:info, gettext("Your password was changed. Log in with the new one."))
         |> push_navigate(to: ~p"/users/log-in")}

      {:error, changeset} ->
        {:noreply, assign(socket, :form, to_form(%{changeset | action: :insert}, as: "user"))}
    end
  end
end
