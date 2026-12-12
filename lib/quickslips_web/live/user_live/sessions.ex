defmodule QuickSlipsWeb.UserLive.Sessions do
  @moduledoc """
  The devices page: where the account is signed in (the browser and system, when each was signed in, which one is this),
  with a button to sign out of one, and one to sign out of all the others. Dwarpal keeps the browser, the system and the
  time; it does not keep a place, and this page does not show the address of the device.
  """
  use QuickSlipsWeb, :live_view

  # A live navigation does not run the router's plugs, so the login is checked here too.
  on_mount {Dwarpal.Auth.LiveHooks, :require_authenticated}

  alias Dwarpal.Accounts
  alias QuickSlips.Auth

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_scope={@current_scope}
      locale={@locale}
      active={:settings}
      title={gettext("Your devices")}
      subtitle={gettext("Where you are logged in. Log out of any you do not recognise.")}
    >
      <div class="max-w-3xl space-y-6">
        <ul
          id="sessions"
          class="divide-y divide-line rounded-card border border-line bg-surface shadow-card"
        >
          <li
            :for={session <- @sessions}
            id={"session_#{session.id}"}
            class="flex flex-wrap items-center justify-between gap-3 p-4 sm:p-5"
          >
            <div class="min-w-0">
              <p class="flex flex-wrap items-center gap-2 font-medium text-ink">
                <.icon name="hero-computer-desktop" class="size-5 text-ink-muted" />
                {session.device || gettext("Unknown device")}
                <.badge :if={session.current?} tone={:success}>{gettext("This device")}</.badge>
              </p>
              <p class="mt-1 text-sm text-ink-muted">
                {gettext("Logged in %{time}", time: format_time(session.inserted_at))}
                <span :if={session.remember_me}>· {gettext("Stays logged in")}</span>
              </p>
            </div>
            <.button
              :if={!session.current?}
              id={"revoke_#{session.id}"}
              variant="secondary"
              phx-click="revoke"
              phx-value-id={session.id}
              data-confirm={gettext("Log out of this device?")}
              aria-label={
                gettext("Log out of %{device}", device: session.device || gettext("Unknown device"))
              }
            >
              {gettext("Log out")}
            </.button>
          </li>
        </ul>

        <div :if={Enum.any?(@sessions, &(!&1.current?))}>
          <.button
            id="revoke_others"
            variant="secondary"
            phx-click="revoke_others"
            data-confirm={gettext("Log out of every other device?")}
          >
            {gettext("Log out of all other devices")}
          </.button>
        </div>

        <p
          :if={Enum.all?(@sessions, & &1.current?)}
          id="no-other-sessions"
          class="text-sm text-ink-muted"
        >
          {gettext("You are logged in on this device only.")}
        </p>

        <p>
          <.link
            navigate={~p"/users/settings"}
            class="text-sm font-semibold text-primary hover:underline"
          >
            {gettext("Back to settings")}
          </.link>
        </p>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, session, socket) do
    {:ok,
     socket
     |> assign(:token, session["user_token"])
     |> assign(:page_title, gettext("Your devices"))
     |> load()}
  end

  @impl true
  def handle_event("revoke", %{"id" => id}, socket) do
    case Accounts.revoke_user_session(user(socket), id) do
      {:ok, token} ->
        # Closes any page the device has open.
        Dwarpal.Auth.disconnect_sessions([token])
        {:noreply, socket |> put_flash(:info, gettext("Logged out of that device.")) |> load()}

      :error ->
        {:noreply,
         socket |> put_flash(:error, gettext("That device was already logged out.")) |> load()}
    end
  end

  def handle_event("revoke_others", _params, socket) do
    Auth.revoke_other_sessions(user(socket), socket.assigns.token)

    {:noreply, socket |> put_flash(:info, gettext("Logged out of all other devices.")) |> load()}
  end

  defp user(socket), do: Auth.user(socket.assigns.current_scope)

  defp load(socket) do
    assign(socket, :sessions, Accounts.list_user_sessions(user(socket), socket.assigns.token))
  end

  defp format_time(datetime), do: Calendar.strftime(datetime, "%-d %b %Y, %H:%M UTC")
end
