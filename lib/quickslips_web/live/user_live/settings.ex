defmodule QuickSlipsWeb.UserLive.Settings do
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
      title="Settings"
      subtitle="Manage your account email address and password settings"
    >
      <div class="space-y-8">
        <.alert
          :if={!@confirmed?}
          id="unconfirmed-notice"
          kind={:warning}
          title={gettext("Your email address is not confirmed yet")}
        >
          {gettext("Open the link we sent you when you signed up.")}
          <.link
            id="resend-confirmation-link"
            navigate={~p"/users/confirm"}
            class="font-semibold text-primary hover:text-primary-hover hover:underline"
          >
            {gettext("Send it again")}
          </.link>
        </.alert>

        <.form_section id="email" title="Email address" text="Where we send your log-in links.">
          <.form
            for={@email_form}
            id="email_form"
            phx-submit="update_email"
            phx-change="validate_email"
            class="max-w-md"
          >
            <.input
              field={@email_form[:email]}
              type="email"
              label="Email"
              autocomplete="username"
              spellcheck="false"
              required
              help="We send a confirmation link to the new address. Your email changes after you open it."
            />
            <.input
              :if={@has_password?}
              name="current_password"
              id="current_password_for_email"
              type="password"
              label="Current password"
              value={@email_form_current_password}
              errors={@email_form_password_errors}
              autocomplete="current-password"
              spellcheck="false"
              required
            />
            <div class="mt-4">
              <.button phx-disable-with="Changing...">Change Email</.button>
            </div>
          </.form>
        </.form_section>

        <.form_section id="password" title="Password" text="Choose a new password for this account.">
          <.form
            for={@password_form}
            id="password_form"
            action={~p"/users/settings/password"}
            method="post"
            phx-change="validate_password"
            phx-submit="update_password"
            phx-trigger-action={@trigger_submit}
            class="max-w-md"
          >
            <.input
              :if={@has_password?}
              name="current_password"
              id="current_password_for_password"
              type="password"
              label="Current password"
              value={@current_password}
              autocomplete="current-password"
              spellcheck="false"
              required
            />
            <p :if={@has_password?} class="-mt-2 text-sm/6">
              <.link
                id="forgot-password-link"
                navigate={~p"/users/reset-password"}
                class="font-semibold text-primary hover:text-primary-hover hover:underline"
              >
                {gettext("Forgot your password?")}
              </.link>
            </p>
            <input :if={!@has_password?} type="hidden" name="current_password" value="" />
            <.input
              field={@password_form[:password]}
              type="password"
              label="New password"
              autocomplete="new-password"
              spellcheck="false"
              required
              help="At least 8 characters."
            />
            <.input
              field={@password_form[:password_confirmation]}
              type="password"
              label="Confirm new password"
              autocomplete="new-password"
              spellcheck="false"
            />
            <div class="mt-4">
              <.button phx-disable-with="Saving...">Save Password</.button>
            </div>
          </.form>
        </.form_section>

        <.form_section
          id="devices"
          title={gettext("Devices")}
          text={gettext("See where you are logged in, and log out of any device.")}
        >
          <.button id="devices-link" navigate={~p"/users/sessions"} variant="secondary">
            <.icon name="hero-computer-desktop" class="size-5" /> {gettext("Your devices")}
          </.button>
        </.form_section>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    user = Auth.user(socket.assigns.current_scope)

    socket =
      socket
      |> assign(:has_password?, user.hashed_password != nil)
      |> assign(:confirmed?, Accounts.confirmed?(user))
      |> assign(:current_password, nil)
      |> assign(:email_form_current_password, nil)
      |> assign(:email_form_password_errors, [])
      |> assign(
        :email_form,
        to_form(Accounts.change_user_email(user, %{}, validate_unique: false), as: "user")
      )
      |> assign(:password_form, to_form(Accounts.change_user_password(user), as: "user"))
      |> assign(:trigger_submit, false)
      |> assign(:page_title, "Settings")

    {:ok, socket}
  end

  @impl true
  def handle_event("validate_email", %{"user" => user_params} = params, socket) do
    email_form =
      Auth.user(socket.assigns.current_scope)
      |> Accounts.change_user_email(user_params, validate_unique: false)
      |> Map.put(:action, :validate)
      |> to_form(as: "user")

    {:noreply,
     assign(socket,
       email_form: email_form,
       email_form_current_password: params["current_password"]
     )}
  end

  def handle_event("update_email", %{"user" => user_params} = params, socket) do
    user = Auth.user(socket.assigns.current_scope)

    # The e-mail that confirms the new address is in the language of the account (`user.locale`), and a notice goes
    # to the old address.
    case Accounts.request_user_email_change(
           user,
           params["current_password"],
           user_params,
           &url(~p"/users/settings/confirm-email/#{&1}")
         ) do
      {:ok, _new_email} ->
        info = "A link to confirm your email change has been sent to the new address."

        {:noreply,
         socket
         |> put_flash(:info, info)
         |> assign(email_form_current_password: nil, email_form_password_errors: [])
         |> assign(:email_form, to_form(Accounts.change_user_email(user), as: "user"))}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply,
         socket
         |> assign(email_form_password_errors: field_errors(changeset, :current_password))
         |> assign(:email_form, to_form(changeset, as: "user", action: :insert))}

      {:error, _delivery} ->
        {:noreply,
         put_flash(socket, :error, "We could not send the e-mail. Please try again later.")}
    end
  end

  def handle_event("validate_password", %{"user" => user_params} = params, socket) do
    password_form =
      Auth.user(socket.assigns.current_scope)
      |> Accounts.change_user_password(user_params)
      |> Map.put(:action, :validate)
      |> to_form(as: "user")

    {:noreply,
     assign(socket, password_form: password_form, current_password: params["current_password"])}
  end

  # The form is sent on to a controller when it is good: changing the password ends every session, this one included,
  # so the person is logged in again with a new one there.
  def handle_event("update_password", %{"user" => user_params}, socket) do
    changeset =
      Accounts.change_user_password(Auth.user(socket.assigns.current_scope), user_params)

    if changeset.valid? do
      {:noreply, assign(socket, trigger_submit: true)}
    else
      {:noreply,
       assign(socket, password_form: to_form(%{changeset | action: :insert}, as: "user"))}
    end
  end

  defp field_errors(changeset, field) do
    for {^field, {message, _opts}} <- changeset.errors, do: message
  end
end
