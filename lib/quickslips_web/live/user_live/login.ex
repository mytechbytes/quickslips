defmodule QuickSlipsWeb.UserLive.Login do
  use QuickSlipsWeb, :live_view

  # A live navigation does not run the router's plugs, so a signed-in visitor is sent away here too.
  on_mount {Dwarpal.Auth.LiveHooks, :redirect_if_authenticated}

  alias Dwarpal.Accounts
  alias QuickSlips.AuthLimits
  alias QuickSlipsWeb.AuthMessages
  alias QuickSlipsWeb.ClientSession
  alias QuickSlipsWeb.TurnstileCheck

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} locale={@locale}>
      <.auth_card
        title={gettext("Log in to QuickSlips")}
        subtitle={gettext("Welcome back.")}
      >
        <.alert
          :if={local_mail_adapter?()}
          kind={:info}
          title="You are running the local mail adapter."
          class="mb-5"
        >
          To see sent emails, visit <.link href="/dev/mailbox" class="font-semibold underline">the mailbox page</.link>.
        </.alert>

        <.tabs id="login-tabs" variant="pills">
          <:tab id="password" label={gettext("Password")}>
            <.form
              :let={f}
              for={@form}
              id="login_form_password"
              action={~p"/users/log-in"}
              phx-submit="submit_password"
              phx-trigger-action={@trigger_submit}
            >
              <.input
                field={f[:email]}
                type="email"
                label={gettext("Email address")}
                autocomplete="username"
                spellcheck="false"
                required
                phx-mounted={JS.focus()}
              />
              <.input
                field={@form[:password]}
                type="password"
                label={gettext("Password")}
                autocomplete="current-password"
                spellcheck="false"
              />
              <p class="-mt-2 text-sm/6">
                <.link
                  id="forgot-password-link"
                  navigate={~p"/users/reset-password"}
                  class="font-semibold text-primary hover:text-primary-hover hover:underline"
                >
                  {gettext("Forgot your password?")}
                </.link>
              </p>
              <%!-- The token of the Turnstile check goes with the form: the browser sends it, not the LiveView. It is only asked for after several wrong passwords. --%>
              <div id="login-turnstile-token" phx-update="ignore">
                <input type="hidden" name={@form[:turnstile_token].name} value="" />
              </div>
              <div class="mt-4 space-y-3">
                <.button name={@form[:remember_me].name} value="true" block>
                  {gettext("Log in and stay logged in")}
                </.button>
                <.button variant="secondary" block>{gettext("Log in only this time")}</.button>
              </div>
            </.form>
          </:tab>
          <:tab id="link" label={gettext("Email link")}>
            <.form
              :let={f}
              for={@form}
              id="login_form_magic"
              action={~p"/users/log-in"}
              phx-submit="submit_magic"
            >
              <.input
                field={f[:email]}
                type="email"
                label={gettext("Email address")}
                autocomplete="username"
                spellcheck="false"
                required
                help={gettext("We email you a link that logs you in. No password needed.")}
              />
              <.button block class="mt-4">
                <.icon name="hero-envelope" class="size-5" /> {gettext("Email me a link")}
              </.button>
            </.form>
          </:tab>
        </.tabs>

        <.turnstile_check
          id="login-turnstile"
          site_key={@turnstile_site_key}
          fill="#login-turnstile-token input"
        />

        <div class="mt-6">
          <.divider>{gettext("or")}</.divider>
          <div class="mt-6 space-y-3">
            <.google_button />
            <.microsoft_button />
          </div>
        </div>

        <:footer>
          {gettext("New here?")}
          <.link
            navigate={~p"/users/register"}
            class="font-semibold text-primary hover:text-primary-hover hover:underline"
          >
            {gettext("Sign up")}
          </.link>
        </:footer>
      </.auth_card>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, session, socket) do
    email = Phoenix.Flash.get(socket.assigns.flash, :email)
    form = to_form(%{"email" => email}, as: "user")

    {:ok,
     socket
     |> assign(form: form, trigger_submit: false, page_title: gettext("Log in"))
     |> assign(:client_ip, ClientSession.client_ip(session))
     |> TurnstileCheck.mount()}
  end

  @impl true
  def handle_event("turnstile", %{"token" => token}, socket) do
    {:noreply, TurnstileCheck.put_token(socket, token)}
  end

  # The password is checked by the controller that the form is sent to, which does its own counting (wrong passwords)
  # and asks for the Turnstile check only after several of them.
  def handle_event("submit_password", _params, socket) do
    {:noreply, assign(socket, :trigger_submit, true)}
  end

  # An e-mail goes to whatever address is typed, so the check comes first and every address is counted. The answer is
  # the same whether the address has an account or not, and it comes as quickly: Dwarpal sends in a task.
  #
  # The check (Turnstile) is given to Dwarpal, which verifies it before it does anything (`QuickSlips.TurnstileCaptcha`);
  # a form with no token at all is turned away here, before it uses a count.
  def handle_event("submit_magic", %{"user" => %{"email" => email}}, socket)
      when is_binary(email) do
    with :ok <- token_given(socket),
         :ok <- AuthLimits.check_mail(socket.assigns.client_ip, email),
         :ok <-
           Accounts.request_login_link(email, &url(~p"/users/log-in/#{&1}"),
             ip: socket.assigns.client_ip,
             captcha: socket.assigns.turnstile_token
           ) do
      info =
        gettext(
          "If your email is in our system, you will receive instructions for logging in shortly. If it does not arrive, check your spam folder."
        )

      {:noreply,
       socket
       |> put_flash(:info, info)
       |> push_navigate(to: ~p"/users/log-in")}
    else
      {:error, :check_failed} -> refuse(socket, AuthMessages.check_failed())
      {:error, :captcha} -> refuse(socket, AuthMessages.check_failed())
      {:error, {:slow_down, _seconds}} -> refuse(socket, AuthMessages.too_many_mails())
      {:error, {:rate_limited, _seconds}} -> refuse(socket, AuthMessages.too_many_mails())
    end
  end

  defp token_given(%{assigns: %{turnstile_token: token}}) when is_binary(token), do: :ok
  defp token_given(_socket), do: {:error, :check_failed}

  defp refuse(socket, message),
    do: {:noreply, socket |> put_flash(:error, message) |> TurnstileCheck.renew()}

  defp local_mail_adapter? do
    Application.get_env(:quickslips, QuickSlips.Mailer)[:adapter] == Swoosh.Adapters.Local
  end
end
