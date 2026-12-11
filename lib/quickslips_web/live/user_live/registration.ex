defmodule QuickSlipsWeb.UserLive.Registration do
  use QuickSlipsWeb, :live_view

  # A live navigation does not run the router's plugs, so a signed-in visitor is sent away here too.
  on_mount {Dwarpal.Auth.LiveHooks, :redirect_if_authenticated}

  alias Dwarpal.Accounts
  alias Dwarpal.Accounts.User
  alias QuickSlips.AuthLimits
  alias QuickSlipsWeb.AuthMessages
  alias QuickSlipsWeb.ClientSession
  alias QuickSlipsWeb.TurnstileCheck

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} locale={@locale}>
      <.auth_card
        title={gettext("Create your account")}
        subtitle={gettext("Free to start. You will confirm your email next.")}
      >
        <.form for={@form} id="registration_form" phx-submit="save" phx-change="validate">
          <.input
            field={@form[:email]}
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
            autocomplete="new-password"
            spellcheck="false"
            required
            help={gettext("At least 8 characters.")}
          />

          <.turnstile_check id="registration-turnstile" site_key={@turnstile_site_key} />

          <div class="pt-2">
            <.button phx-disable-with={gettext("Creating account...")} block>
              {gettext("Sign up")}
            </.button>
          </div>
        </.form>

        <div class="mt-6">
          <.divider>{gettext("or")}</.divider>
          <div class="mt-6 space-y-3">
            <.google_button />
            <.microsoft_button />
          </div>
        </div>

        <:footer>
          {gettext("Already have an account?")}
          <.link
            navigate={~p"/users/log-in"}
            class="font-semibold text-primary hover:text-primary-hover hover:underline"
          >
            {gettext("Log in")}
          </.link>
        </:footer>
      </.auth_card>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, session, socket) do
    changeset = Accounts.change_user_registration(%User{}, %{}, validate_unique: false)

    socket =
      socket
      |> assign(:page_title, gettext("Sign up"))
      |> assign(:client_ip, ClientSession.client_ip(session))
      |> TurnstileCheck.mount()
      |> assign_form(changeset)

    {:ok, socket, temporary_assigns: [form: nil]}
  end

  @impl true
  def handle_event("turnstile", %{"token" => token}, socket) do
    {:noreply, TurnstileCheck.put_token(socket, token)}
  end

  # What is wrong with the form is told first, and costs nothing: no token is used and nothing is counted until
  # the form is good. Then the count of e-mails, then Dwarpal, which verifies the check (Turnstile, through
  # `QuickSlips.TurnstileCaptcha`) before it does anything.
  #
  # The page never says whether the address already has an account (`sign_in: [registration: [quiet: true]]`):
  # `Accounts.sign_up/3` makes the account for a new address, and for an address that has one it only sends the owner
  # an e-mail (a link to log in, or the confirmation again), and in both cases the answer is the same.
  def handle_event("save", %{"user" => user_params}, socket) do
    form = Accounts.change_user_registration(%User{}, user_params, validate_unique: false)

    with true <- form.valid?,
         :ok <- token_given(socket),
         :ok <- AuthLimits.check_mail(socket.assigns.client_ip, user_params["email"]),
         {:ok, email} <-
           Accounts.sign_up(
             account_attrs(user_params, socket),
             &url(~p"/users/confirm/#{&1}"),
             login_url_fun: &url(~p"/users/log-in/#{&1}"),
             ip: socket.assigns.client_ip,
             captcha: socket.assigns.turnstile_token
           ) do
      {:noreply,
       socket
       |> put_flash(
         :info,
         gettext(
           "An email was sent to %{email}, please follow the link in it to confirm your account. If it does not arrive, check your spam folder.",
           email: email
         )
       )
       |> push_navigate(to: ~p"/users/log-in")}
    else
      false ->
        {:noreply, assign_form(socket, Map.put(form, :action, :insert))}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, socket |> assign_form(changeset) |> TurnstileCheck.renew()}

      {:error, :check_failed} ->
        {:noreply,
         socket |> put_flash(:error, AuthMessages.check_failed()) |> TurnstileCheck.renew()}

      {:error, :captcha} ->
        {:noreply,
         socket |> put_flash(:error, AuthMessages.check_failed()) |> TurnstileCheck.renew()}

      {:error, {:slow_down, _seconds}} ->
        {:noreply,
         socket |> put_flash(:error, AuthMessages.too_many_mails()) |> TurnstileCheck.renew()}

      {:error, {:rate_limited, _seconds}} ->
        {:noreply,
         socket |> put_flash(:error, AuthMessages.too_many_mails()) |> TurnstileCheck.renew()}
    end
  end

  def handle_event("validate", %{"user" => user_params}, socket) do
    changeset = Accounts.change_user_registration(%User{}, user_params, validate_unique: false)
    {:noreply, assign_form(socket, Map.put(changeset, :action, :validate))}
  end

  # The language of the page is saved on the new account, so the e-mails to it come in that language.
  defp account_attrs(user_params, socket),
    do: Map.put(user_params, "locale", socket.assigns.locale.code)

  defp token_given(%{assigns: %{turnstile_token: token}}) when is_binary(token), do: :ok
  defp token_given(_socket), do: {:error, :check_failed}

  defp assign_form(socket, %Ecto.Changeset{} = changeset) do
    form = to_form(changeset, as: "user")
    assign(socket, form: form)
  end
end
