defmodule QuickSlipsWeb.UserLive.ResendConfirmation do
  @moduledoc """
  "Send the confirmation e-mail again", for an address that has not been confirmed. The answer is the same for every
  address: one that has no account, one that is confirmed and one that is not (`QuickSlips.Confirmations`). The brakes
  are the ones of the other e-mail forms.
  """
  use QuickSlipsWeb, :live_view

  alias QuickSlips.{Auth, AuthLimits, Confirmations}
  alias QuickSlipsWeb.{AuthMessages, ClientSession, TurnstileCheck}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} locale={@locale}>
      <.auth_card
        title={gettext("Confirm your email address")}
        subtitle={gettext("Did the confirmation email not arrive? We will send you a new link.")}
        icon="hero-envelope"
      >
        <.form for={@form} id="resend_confirmation_form" phx-submit="send_instructions">
          <.input
            field={@form[:email]}
            type="email"
            label={gettext("Email address")}
            autocomplete="username"
            spellcheck="false"
            required
            phx-mounted={JS.focus()}
          />

          <.turnstile_check id="resend-confirmation-turnstile" site_key={@turnstile_site_key} />

          <div class="pt-2">
            <.button phx-disable-with={gettext("Sending...")} block>
              {gettext("Send the confirmation again")}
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
    email =
      case Auth.user(socket.assigns.current_scope) do
        %{email: email} -> email
        nil -> Phoenix.Flash.get(socket.assigns.flash, :email)
      end

    {:ok,
     socket
     |> assign(:form, to_form(%{"email" => email}, as: "user"))
     |> assign(:page_title, gettext("Confirm your email address"))
     |> assign(:client_ip, ClientSession.client_ip(session))
     |> TurnstileCheck.mount()}
  end

  @impl true
  def handle_event("turnstile", %{"token" => token}, socket) do
    {:noreply, TurnstileCheck.put_token(socket, token)}
  end

  def handle_event("send_instructions", %{"user" => %{"email" => email}}, socket)
      when is_binary(email) do
    with :ok <- token_given(socket),
         :ok <- AuthLimits.check_mail(socket.assigns.client_ip, email),
         :ok <-
           Confirmations.request(email, &url(~p"/users/confirm/#{&1}"),
             ip: socket.assigns.client_ip,
             captcha: socket.assigns.turnstile_token
           ) do
      info =
        gettext(
          "If your email is in our system and not confirmed yet, you will receive a confirmation link shortly. If it does not arrive, check your spam folder."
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

  defp after_path(socket) do
    if Auth.signed_in?(socket.assigns.current_scope),
      do: ~p"/users/settings",
      else: ~p"/users/log-in"
  end
end
