defmodule QuickSlipsWeb.UserLive.MagicLink do
  @moduledoc """
  The page the link of the "log in" e-mail opens. It shows who is about to log in and asks for a click: logging in
  automatically would let a mail scanner that opens links use up the link, which works once.
  """
  use QuickSlipsWeb, :live_view

  # A live navigation does not run the router's plugs, so a signed-in visitor is sent away here too.
  on_mount {Dwarpal.Auth.LiveHooks, :redirect_if_authenticated}

  alias Dwarpal.Accounts

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} locale={@locale}>
      <.auth_card title={gettext("Welcome")} subtitle={@email} icon="hero-shield-check">
        <.form
          for={@form}
          id="login_form"
          phx-mounted={JS.focus_first()}
          phx-submit="submit"
          action={~p"/users/log-in"}
          phx-trigger-action={@trigger_submit}
        >
          <input type="hidden" name={@form[:token].name} value={@form[:token].value} />
          <div class="space-y-3">
            <.button
              name={@form[:remember_me].name}
              value="true"
              phx-disable-with={gettext("Logging in...")}
              block
            >
              {gettext("Keep me logged in on this device")}
            </.button>
            <.button variant="secondary" phx-disable-with={gettext("Logging in...")} block>
              {gettext("Log me in only this time")}
            </.button>
          </div>
        </.form>
      </.auth_card>
    </Layouts.app>
    """
  end

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    if user = Accounts.get_user_by_magic_link_token(token) do
      form = to_form(%{"token" => token}, as: "user")

      {:ok,
       assign(socket,
         email: user.email,
         form: form,
         trigger_submit: false,
         page_title: gettext("Welcome")
       ), temporary_assigns: [form: nil]}
    else
      {:ok,
       socket
       |> put_flash(:error, gettext("Magic link is invalid or it has expired."))
       |> push_navigate(to: ~p"/users/log-in")}
    end
  end

  @impl true
  def handle_event("submit", %{"user" => params}, socket) do
    {:noreply, assign(socket, form: to_form(params, as: "user"), trigger_submit: true)}
  end
end
