defmodule QuickSlipsWeb.ContactLive do
  @moduledoc """
  `/contact`: where a visitor writes to the owner of the site to ask for a change, give feedback, report a problem
  or raise a complaint or dispute.

  The form is the `<pratham-form>` web component of Pratham Desk: the browser sends the message straight there,
  and the component asks before it sends and answers in a pop-up. Nothing passes through this server. The
  component's script is loaded by the `PrathamForm` hook (`assets/js/app.js`), and its colours are set in
  `assets/css/theme.css`.

  It is a public page of the `:current_user` live session like the others, so a visitor and a logged-in user both
  reach it with a live navigation, and it sits above `/:locale` in the router.

  The page leaves `<pratham-form>` empty, so Pratham Desk draws the kinds of message and the fields.
  """
  use QuickSlipsWeb, :live_view

  alias QuickSlips.Contact
  alias QuickSlips.Site

  # The public key of the "Contact us" form in Pratham Desk. It only takes messages from the live site.
  @form_key "pk_oldpy7bGtCH0vLjjW0hZK4Dc"

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       page_title: gettext("Contact"),
       contact_email: Site.contact_email(),
       form_key: @form_key,
       available?: Contact.available?()
     )}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} locale={@locale} active={:contact}>
      <div class="mx-auto max-w-2xl py-10">
        <h1
          id="contact-title"
          class="font-display text-3xl font-semibold tracking-tight text-ink sm:text-4xl"
        >
          {gettext("How can we help?")}
        </h1>
        <p id="contact-lead" class="mt-3 text-base/7 text-ink-muted">
          {gettext(
            "Want something changed or added? Have feedback? Something not working, or a dispute to sort out? Tell us here and we will read your message."
          )}
        </p>

        <.alert :if={!@available?} id="contact-unavailable" kind={:info} class="mt-8">
          {gettext("The contact form is not available at the moment.")}
        </.alert>

        <.contact_form
          :if={@available?}
          form_key={@form_key}
          contact_email={@contact_email}
        />
      </div>
    </Layouts.app>
    """
  end

  attr :form_key, :string, required: true
  attr :contact_email, :string, required: true

  defp contact_form(assigns) do
    ~H"""
    <%!-- The component draws its own elements, so LiveView leaves them alone. --%>
    <div id="contact-form" phx-hook="PrathamForm" phx-update="ignore" class="mt-8">
      <pratham-form
        form-key={@form_key}
        type="contact_us"
        confirm
        confirm-label={gettext("Send message")}
        button-label={gettext("Send message")}
        class="block"
      >
      </pratham-form>
    </div>
    <p id="contact-email-fallback" class="mt-6 text-sm/6 text-ink-muted">
      {gettext("Prefer e-mail?")}
      <a
        href={"mailto:" <> @contact_email}
        class="rounded-field font-medium text-primary hover:text-primary-hover focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-focus"
      >
        {@contact_email}
      </a>
    </p>
    """
  end
end
