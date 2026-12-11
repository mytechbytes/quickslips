defmodule QuickSlipsWeb.UserLive.ForgotPassword do
  @moduledoc """
  "Forgot your password?": asks for the e-mail address and sends a link to set a new password. The answer is the same
  whether the address has an account or not, and so is the time it takes (Dwarpal sends in a task). The brakes are the
  ones of the other e-mail forms: the Turnstile check, the count of e-mails (`QuickSlips.AuthLimits`) and Dwarpal's own
  count of reset requests.

  Open to a person who is signed in too: the settings page asks for the current password, and a person who has
  forgotten it is sent here from there.
  """
  use QuickSlipsWeb, :live_view

  alias Dwarpal.Accounts
  alias QuickSlips.{Auth, AuthLimits}
  alias QuickSlipsWeb.{AuthMessages, ClientSession, TurnstileCheck}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} locale={@locale}>
      <.auth_card
        title={gettext("Forgot your password?")}
        subtitle={
          gettext("Tell us your email address and we will email you a link to choose a new one.")
        }
        icon="hero-key"
      >
        <.form for={@form} id="reset_password_form" phx-submit="send_email">
          <.input
            field={@form[:email]}
            type="email"
            label={gettext("Email address")}
            autocomplete="username"
            spellcheck="false"
            required
            phx-mounted={JS.focus()}
          />

          <.turnstile_check id="reset-password-turnstile" site_key={@turnstile_site_key} />

          <div class="pt-2">
            <.button phx-disable-with={gettext("Sending...")} block>
              <.icon name="hero-envelope" class="size-5" /> {gettext("Email me a reset link")}
            </.button>
          </div>
        </.form>

        <:footer>
          <.link
            navigate={~p"/users/log-in"}
            class="font-semibold text-primary hover:text-primary-hover hover:underline"
          >
            {gettext("Back to log in")}
          </.link>
        </:footer>
      </.auth_card>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, session, socket) do
    # A signed-in person has the address at hand.
    email = Phoenix.Flash.get(socket.assigns.flash, :email) || signed_in_email(socket)

    {:ok,
     socket
     |> assign(:form, to_form(%{"email" => email}, as: "user"))
     |> assign(:page_title, gettext("Forgot your password?"))
     |> assign(:client_ip, ClientSession.client_ip(session))
     |> TurnstileCheck.mount()}
  end

  @impl true
  def handle_event("turnstile", %{"token" => token}, socket) do
    {:noreply, TurnstileCheck.put_token(socket, token)}
  end

  # The same order as the other e-mail forms: a form with no token at all is turned away before it uses a count, then
  # the counts, then Dwarpal, which verifies the check before it does anything.
  def handle_event("send_email", %{"user" => %{"email" => email}}, socket)
      when is_binary(email) do
    with :ok <- token_given(socket),
         :ok <- AuthLimits.check_mail(socket.assigns.client_ip, email),
         :ok <-
           Accounts.request_password_reset(email, &url(~p"/users/reset-password/#{&1}"),
             ip: socket.assigns.client_ip,
             captcha: socket.assigns.turnstile_token
           ) do
      info =
        gettext(
          "If your email is in our system, you will receive instructions to reset your password shortly. If it does not arrive, check your spam folder."
        )

      {:noreply, socket |> put_flash(:info, info) |> push_navigate(to: after_path(socket))}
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

  defp signed_in_email(socket) do
    case Auth.user(socket.assigns.current_scope) do
      %{email: email} -> email
      nil -> nil
    end
  end

  # A signed-in person goes back to the settings page, the others to the log-in page.
  defp after_path(socket) do
    if Auth.signed_in?(socket.assigns.current_scope),
      do: ~p"/users/settings",
      else: ~p"/users/log-in"
  end
end
