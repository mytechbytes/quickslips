defmodule QuickSlipsWeb.UI do
  @moduledoc """
  The rest of the component library, one function per snippet in `design/components/`.

  `QuickSlipsWeb.CoreComponents` holds the pieces every Phoenix app has (button, input,
  flash, table). This module holds the others: badges, alerts, cards, tabs, menus and the
  pieces of the sign-in pages. All of them use design tokens only (see `assets/css/theme.css`).

  Anything that keeps its own open or closed state (a menu, a dialog) is built on a
  Tailwind Plus Elements tag such as `<el-dropdown>`. Give those elements a stable `id`
  and, where the content never changes, `phx-update="ignore"` on the wrapper, so a LiveView
  patch does not reset them.
  """
  use Phoenix.Component
  use Gettext, backend: QuickSlipsWeb.Gettext

  use Phoenix.VerifiedRoutes,
    endpoint: QuickSlipsWeb.Endpoint,
    router: QuickSlipsWeb.Router,
    statics: QuickSlipsWeb.static_paths()

  import QuickSlipsWeb.CoreComponents, only: [icon: 1]

  alias Phoenix.LiveView.JS
  alias QuickSlips.Locales
  alias QuickSlips.Regions

  @doc "True when the scope carries a logged-in user (see `QuickSlips.Auth`)."
  defdelegate signed_in?(scope), to: QuickSlips.Auth

  @doc "Two letters for an avatar: from the name when there is one, else from the email."
  def initials(user) do
    source = if user.name in [nil, ""], do: user.email, else: user.name

    source
    |> String.split(~r/[\s@._-]+/, trim: true)
    |> Enum.map(&String.first/1)
    |> Enum.take(2)
    |> Enum.join()
    |> String.upcase()
  end

  ## Brand

  attr :id, :string, default: "logo"
  attr :navigate, :string, default: "/"
  attr :tone, :atom, values: [:ink, :sidebar], default: :ink

  def wordmark(assigns) do
    ~H"""
    <.link
      id={@id}
      navigate={@navigate}
      class={[
        "inline-flex items-center gap-2.5 rounded-field font-display text-xl font-bold tracking-tight focus-visible:outline-2 focus-visible:outline-offset-2",
        @tone == :ink && "text-ink focus-visible:outline-focus",
        @tone == :sidebar && "text-on-sidebar focus-visible:outline-on-sidebar"
      ]}
    >
      <%!-- The mark is a picture with its own colours, the same in both themes. The name beside it is text. --%>
      <img src={~p"/images/logo-mark.svg"} alt="" width="28" height="28" class="size-7 shrink-0" />
      QuickSlips
    </.link>
    """
  end

  ## Small pieces

  @doc """
  A small label with a tone.

      <.badge tone={:success}>Paid</.badge>
  """
  attr :tone, :atom,
    values: [:neutral, :primary, :success, :warning, :danger, :info, :accent],
    default: :neutral

  attr :mono, :boolean, default: false
  slot :inner_block, required: true

  def badge(assigns) do
    ~H"""
    <span class={[
      "inline-flex items-center gap-1 rounded-full px-2 py-1 text-xs font-medium ring-1 ring-inset",
      badge_tone(@tone),
      @mono && "font-mono"
    ]}>
      {render_slot(@inner_block)}
    </span>
    """
  end

  defp badge_tone(:neutral), do: "bg-surface-muted text-ink-muted ring-line"
  defp badge_tone(:primary), do: "bg-primary-soft text-primary ring-primary/20"
  defp badge_tone(:success), do: "bg-success-soft text-success ring-success/20"
  defp badge_tone(:warning), do: "bg-warning-soft text-warning ring-warning/20"
  defp badge_tone(:danger), do: "bg-danger-soft text-danger ring-danger/20"
  defp badge_tone(:info), do: "bg-info-soft text-info ring-info/20"
  defp badge_tone(:accent), do: "bg-accent-soft text-ink ring-accent/40"

  @doc """
  A round avatar with initials.

      <.avatar initials="AM" />
  """
  attr :initials, :string, required: true
  attr :class, :string, default: "size-9"

  def avatar(assigns) do
    ~H"""
    <span
      class={[
        "flex shrink-0 items-center justify-center rounded-full bg-primary text-sm font-semibold text-on-primary",
        @class
      ]}
      aria-hidden="true"
    >
      {@initials}
    </span>
    """
  end

  @doc """
  A message inside the page. Errors and warnings are announced at once (`role="alert"`).

      <.alert kind={:info} title="Heads up">Something to know.</.alert>
  """
  attr :kind, :atom, values: [:info, :success, :warning, :error], default: :info
  attr :title, :string, default: nil
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block

  def alert(assigns) do
    ~H"""
    <div
      role={if @kind in [:warning, :error], do: "alert", else: "status"}
      class={["rounded-field p-4 ring-1 ring-inset", alert_tone(@kind), @class]}
      {@rest}
    >
      <div class="flex">
        <div class="shrink-0">
          <.icon name={alert_icon(@kind)} class={["size-5", alert_icon_tone(@kind)]} />
        </div>
        <div class="ml-3 grow">
          <p :if={@title} class="text-sm/5 font-semibold text-ink">{@title}</p>
          <div :if={@inner_block != []} class={["text-sm/5 text-ink-muted", @title && "mt-1"]}>
            {render_slot(@inner_block)}
          </div>
        </div>
      </div>
    </div>
    """
  end

  defp alert_tone(:info), do: "bg-info-soft ring-info/20"
  defp alert_tone(:success), do: "bg-success-soft ring-success/20"
  defp alert_tone(:warning), do: "bg-warning-soft ring-warning/20"
  defp alert_tone(:error), do: "bg-danger-soft ring-danger/20"

  defp alert_icon(:info), do: "hero-information-circle"
  defp alert_icon(:success), do: "hero-check-circle"
  defp alert_icon(:warning), do: "hero-exclamation-triangle"
  defp alert_icon(:error), do: "hero-x-circle"

  defp alert_icon_tone(:info), do: "text-info"
  defp alert_icon_tone(:success), do: "text-success"
  defp alert_icon_tone(:warning), do: "text-warning"
  defp alert_icon_tone(:error), do: "text-danger"

  @doc """
  A line with a word in the middle.

      <.divider>or</.divider>
  """
  slot :inner_block, required: true

  def divider(assigns) do
    ~H"""
    <div class="flex items-center gap-x-4">
      <div class="w-full flex-1 border-t border-line"></div>
      <p class="text-sm/6 font-medium text-nowrap text-ink-muted">{render_slot(@inner_block)}</p>
      <div class="w-full flex-1 border-t border-line"></div>
    </div>
    """
  end

  @doc """
  A card with an optional header and footer.

      <.card>
        <:header>Recent documents</:header>
        Body
        <:footer>Footer</:footer>
      </.card>
  """
  slot :header
  slot :footer
  slot :inner_block, required: true

  def card(assigns) do
    ~H"""
    <div class="divide-y divide-line overflow-hidden rounded-card border border-line bg-surface shadow-card">
      <div :if={@header != []} class="px-4 py-4 sm:px-6">{render_slot(@header)}</div>
      <div class="px-4 py-5 sm:p-6">{render_slot(@inner_block)}</div>
      <div :if={@footer != []} class="bg-surface-muted px-4 py-4 sm:px-6">{render_slot(@footer)}</div>
    </div>
    """
  end

  @doc """
  A key figure. Put several inside `<dl class="grid ...">`.

      <.stat label="Credits" value="120" icon="hero-banknotes" />
  """
  attr :label, :string, required: true
  attr :value, :string, required: true
  attr :icon, :string, default: nil
  attr :class, :any, default: nil
  attr :rest, :global, doc: "for example an `id`"
  slot :footer

  def stat(assigns) do
    ~H"""
    <div class={["rounded-card border border-line bg-surface p-5 shadow-card", @class]} {@rest}>
      <dt class="flex items-center gap-x-2 text-sm/6 font-medium text-ink-muted">
        <.icon :if={@icon} name={@icon} class="size-5 text-ink-faint" />{@label}
      </dt>
      <dd class="mt-2 flex flex-wrap items-baseline gap-x-3 gap-y-1">
        <span class="text-3xl/9 font-semibold tracking-tight text-ink tabular-nums">{@value}</span>
      </dd>
      <dd :if={@footer != []} class="mt-3 text-sm/6">{render_slot(@footer)}</dd>
    </div>
    """
  end

  @doc """
  What a list shows when it has nothing in it yet.

      <.empty_state icon="hero-document-text" title="No documents yet">
        Documents you download are kept here.
        <:actions><.button navigate={~p"/"}>New document</.button></:actions>
      </.empty_state>
  """
  attr :icon, :string, required: true
  attr :title, :string, required: true
  slot :inner_block, required: true
  slot :actions

  def empty_state(assigns) do
    ~H"""
    <div class="rounded-card border-2 border-dashed border-line-strong px-6 py-14 text-center sm:py-16">
      <div class="mx-auto flex size-14 items-center justify-center rounded-full bg-primary-soft">
        <.icon name={@icon} class="size-7 text-primary" />
      </div>
      <h2 class="mt-5 text-base/7 font-semibold text-ink">{@title}</h2>
      <p class="mx-auto mt-1 max-w-md text-sm/6 text-ink-muted">{render_slot(@inner_block)}</p>
      <div :if={@actions != []} class="mt-6">{render_slot(@actions)}</div>
    </div>
    """
  end

  @doc """
  Title on the left, the form in a card on the right. Stacked on phones.
  One section is one form.

      <.form_section id="email" title="Email address" text="Where we send your log-in links.">
        <.form ...>...</.form>
      </.form_section>
  """
  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :text, :string, required: true
  slot :inner_block, required: true

  def form_section(assigns) do
    ~H"""
    <section aria-labelledby={"#{@id}-title"} class="grid grid-cols-1 gap-x-8 gap-y-4 md:grid-cols-3">
      <div>
        <h2 id={"#{@id}-title"} class="text-base/7 font-semibold text-ink">{@title}</h2>
        <p class="mt-1 text-sm/6 text-ink-muted">{@text}</p>
      </div>
      <div class="rounded-card border border-line bg-surface p-5 shadow-card sm:p-6 md:col-span-2">
        {render_slot(@inner_block)}
      </div>
    </section>
    """
  end

  ## Sign-in pages

  @doc """
  The centred card on the sign-in, sign-up and confirmation pages.

      <.auth_card title="Log in to QuickSlips" subtitle="Welcome back.">
        ...forms...
        <:footer>New here? <.link navigate={~p"/users/register"}>Sign up</.link></:footer>
      </.auth_card>
  """
  attr :title, :string, required: true
  attr :subtitle, :string, default: nil
  attr :icon, :string, default: nil
  slot :inner_block, required: true
  slot :footer

  def auth_card(assigns) do
    ~H"""
    <div class="flex flex-col justify-center px-4 py-6 sm:px-6 sm:py-10 lg:px-8">
      <div class="sm:mx-auto sm:w-full sm:max-w-md">
        <div
          :if={@icon}
          class="mx-auto mb-5 flex size-14 items-center justify-center rounded-full bg-primary-soft"
        >
          <.icon name={@icon} class="size-7 text-primary" />
        </div>
        <h1 class="text-center font-display text-2xl/9 font-bold tracking-tight text-ink">
          {@title}
        </h1>
        <p :if={@subtitle} class="mt-2 text-center text-sm/6 text-pretty text-ink-muted">
          {@subtitle}
        </p>
      </div>
      <div class="mt-8 sm:mx-auto sm:w-full sm:max-w-md">
        <div class="rounded-card border border-line bg-surface px-5 py-6 shadow-card sm:px-8">
          {render_slot(@inner_block)}
        </div>
        <p :if={@footer != []} class="mt-8 text-center text-sm/6 text-ink-muted">
          {render_slot(@footer)}
        </p>
      </div>
    </div>
    """
  end

  @doc """
  The Cloudflare Turnstile check of a form of the log-in and sign-up pages. It shows itself only when Cloudflare needs
  the visitor to do something; otherwise it is an empty box. Each token goes to the LiveView as a `"turnstile"` event
  (`%{"token" => token}`, or `nil` when the widget has none), and the LiveView asks for a new one with a
  `"turnstile:reset"` event after it has used one (a token is good for one check).

  `fill` is a CSS selector of hidden inputs that get the token as their value, for a form that is not sent by the
  LiveView but by the browser (the log-in with a password): they sit in an element with `phx-update="ignore"`, so a patch
  of the page does not empty them.

  Draws nothing when there is no `site_key`.
  """
  attr :id, :string, required: true
  attr :site_key, :string, default: nil
  attr :fill, :string, default: nil

  def turnstile_check(assigns) do
    ~H"""
    <div
      :if={@site_key}
      id={@id}
      phx-hook="AuthTurnstile"
      phx-update="ignore"
      data-site-key={@site_key}
      data-fill={@fill}
      class="mt-4"
    >
    </div>
    """
  end

  @doc """
  The Continue with Google button. A normal link: it leaves the app for Google. Drawn only when this server has the keys
  of the app registered with Google (`Dwarpal.OAuth.enabled?/1`), so it is never a way to an error page.
  """
  attr :id, :string, default: "google-login"

  def google_button(assigns) do
    ~H"""
    <.social_link
      :if={Dwarpal.OAuth.enabled?(:google)}
      id={@id}
      href={~p"/auth/google"}
      logo={~p"/images/google.svg"}
    >
      {gettext("Continue with Google")}
    </.social_link>
    """
  end

  @doc """
  The Continue with Microsoft button, for personal, work and school accounts. Drawn only when this server has the keys of
  the app registered with Microsoft (`Dwarpal.OAuth.enabled?/1`), so it is never a way to an error page.
  """
  attr :id, :string, default: "microsoft-login"

  def microsoft_button(assigns) do
    ~H"""
    <.social_link
      :if={Dwarpal.OAuth.enabled?(:microsoft)}
      id={@id}
      href={~p"/auth/microsoft"}
      logo={~p"/images/microsoft.svg"}
    >
      {gettext("Continue with Microsoft")}
    </.social_link>
    """
  end

  # One look for every "Continue with ..." button: a plain link (it leaves the app), the logo of the provider and its words.
  attr :id, :string, required: true
  attr :href, :string, required: true
  attr :logo, :string, required: true
  slot :inner_block, required: true

  defp social_link(assigns) do
    ~H"""
    <.link
      id={@id}
      href={@href}
      class="flex min-h-10 sm:min-h-9 w-full items-center justify-center gap-3 rounded-button border border-line-strong bg-surface px-3 text-sm font-semibold text-ink shadow-card hover:bg-surface-muted focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-focus"
    >
      <img src={@logo} alt="" class="size-5" /> {render_slot(@inner_block)}
    </.link>
    """
  end

  @doc """
  Tabs that switch between panels without a round trip to the server (JS commands).

      <.tabs id="login-tabs" variant="pills">
        <:tab id="password" label="Password">...</:tab>
        <:tab id="link" label="Email link">...</:tab>
      </.tabs>
  """
  attr :id, :string, required: true
  attr :variant, :string, values: ~w(underline pills), default: "underline"

  slot :tab, required: true do
    attr :id, :string, required: true
    attr :label, :string, required: true
  end

  def tabs(assigns) do
    assigns = assign(assigns, :keys, Enum.map(assigns.tab, & &1.id))

    ~H"""
    <div id={@id} phx-hook=".Tabs">
      <div
        role="tablist"
        aria-label={@id}
        class={if @variant == "pills", do: "flex gap-x-2", else: "flex gap-x-6 border-b border-line"}
      >
        <button
          :for={{tab, i} <- Enum.with_index(@tab)}
          id={"#{@id}-tab-#{tab.id}"}
          type="button"
          role="tab"
          aria-selected={to_string(i == 0)}
          tabindex={if i == 0, do: "0", else: "-1"}
          aria-controls={"#{@id}-panel-#{tab.id}"}
          phx-click={select_tab(@id, tab.id, @keys)}
          class={[
            tab_class(@variant),
            "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-focus"
          ]}
        >
          {tab.label}
        </button>
      </div>
      <div
        :for={{tab, i} <- Enum.with_index(@tab)}
        id={"#{@id}-panel-#{tab.id}"}
        role="tabpanel"
        aria-labelledby={"#{@id}-tab-#{tab.id}"}
        class={[@variant == "pills" && "pt-5", @variant == "underline" && "pt-6", i != 0 && "hidden"]}
      >
        {render_slot(tab)}
      </div>
    </div>

    <%!-- The arrow keys move between the tabs, like in a desktop app. The clicks do the rest. --%>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".Tabs">
      export default {
        mounted() {
          this.el.addEventListener("keydown", (event) => {
            if (!["ArrowLeft", "ArrowRight", "Home", "End"].includes(event.key)) return

            const tabs = Array.from(this.el.querySelectorAll('[role="tab"]'))
            const current = tabs.indexOf(document.activeElement)
            if (current === -1) return

            event.preventDefault()
            const last = tabs.length - 1
            const next = {
              ArrowLeft: current === 0 ? last : current - 1,
              ArrowRight: current === last ? 0 : current + 1,
              Home: 0,
              End: last,
            }[event.key]

            tabs[next].focus()
            tabs[next].click()
          })
        },
      }
    </script>
    """
  end

  defp tab_class("pills"),
    do:
      "inline-flex min-h-10 sm:min-h-9 items-center rounded-button px-4 text-sm/6 font-medium whitespace-nowrap text-ink-muted hover:bg-surface-muted hover:text-ink aria-selected:bg-primary-soft aria-selected:text-primary sm:min-h-9"

  defp tab_class("underline"),
    do:
      "-mb-px inline-flex min-h-10 sm:min-h-9 items-center border-b-2 border-transparent px-1 text-sm/6 font-medium whitespace-nowrap text-ink-muted hover:border-line-strong hover:text-ink aria-selected:border-primary aria-selected:text-primary"

  # Select one tab and show its panel, hide the others. These JS commands run in the browser.
  defp select_tab(id, selected, keys) do
    Enum.reduce(keys, %JS{}, fn key, js ->
      on? = key == selected
      tab = "##{id}-tab-#{key}"
      panel = "##{id}-panel-#{key}"

      js
      |> JS.set_attribute({"aria-selected", to_string(on?)}, to: tab)
      |> JS.set_attribute({"tabindex", if(on?, do: "0", else: "-1")}, to: tab)
      |> then(
        &if(on?,
          do: JS.remove_class(&1, "hidden", to: panel),
          else: JS.add_class(&1, "hidden", to: panel)
        )
      )
    end)
  end

  ## Menus (Tailwind Plus Elements)

  # The look of a menu panel and of its items.
  @doc false
  def menu_class do
    "origin-top-right rounded-field bg-surface py-1 shadow-pop outline outline-line transition transition-discrete motion-reduce:transition-none " <>
      "[--anchor-gap:--spacing(2)] data-closed:scale-95 data-closed:transform data-closed:opacity-0 " <>
      "data-enter:duration-100 data-enter:ease-out data-leave:duration-75 data-leave:ease-in"
  end

  @doc false
  def menu_item_class,
    do:
      "flex w-full items-center gap-2 px-3 py-2 text-left text-sm/6 text-ink focus:bg-surface-muted focus:outline-hidden"

  @doc """
  The System, Light and Dark switch. Same mechanism as the theme script in `root.html.heex`:
  a click dispatches `phx:set-theme`, the script sets `data-theme` on `<html>` and remembers it.
  """
  attr :id, :string, default: "theme-menu"
  attr :on_dark, :boolean, default: false

  def theme_menu(assigns) do
    ~H"""
    <el-dropdown id={@id} class="relative" phx-update="ignore">
      <button
        id={"#{@id}-trigger"}
        type="button"
        class={[
          "relative flex size-10 sm:size-9 items-center justify-center rounded-full focus-visible:outline-2 focus-visible:outline-offset-2",
          !@on_dark &&
            "text-ink-muted hover:bg-surface-muted hover:text-ink focus-visible:outline-focus",
          @on_dark &&
            "text-on-sidebar/80 hover:bg-on-sidebar/10 hover:text-on-sidebar focus-visible:outline-on-sidebar"
        ]}
      >
        <span class="sr-only">{gettext("Theme")}</span>
        <span class="hero-sun size-5 dark:hidden" aria-hidden="true"></span>
        <span class="hero-moon hidden size-5 dark:block" aria-hidden="true"></span>
      </button>
      <el-menu anchor="bottom end" popover class={["w-44", menu_class()]}>
        <button
          :for={
            {theme, label, ic} <- [
              {"system", gettext("System"), "hero-computer-desktop"},
              {"light", gettext("Light"), "hero-sun"},
              {"dark", gettext("Dark"), "hero-moon"}
            ]
          }
          id={"#{@id}-#{theme}"}
          type="button"
          phx-click={JS.dispatch("phx:set-theme")}
          data-phx-theme={theme}
          class={["group", menu_item_class()]}
        >
          <.icon name={ic} class="size-5 text-ink-muted" />
          {label}
          <.icon
            name="hero-check"
            class={["ml-auto size-4 text-primary opacity-0", theme_check(theme)]}
          />
        </button>
      </el-menu>
    </el-dropdown>
    """
  end

  # The check mark shows for the active choice: the html tag carries data-theme and data-theme-source.
  defp theme_check("system"), do: "[[data-theme-source=system]_&]:opacity-100"
  defp theme_check("light"), do: "[[data-theme-source=user][data-theme=light]_&]:opacity-100"
  defp theme_check("dark"), do: "[[data-theme-source=user][data-theme=dark]_&]:opacity-100"

  @doc "The address of the catalogue of a locale: where a link to \"all templates\" goes (not `/`, which redirects)."
  def home_path(locale), do: Locales.path(locale || Locales.default())

  @doc """
  The name of a country in the language of the page (the names are translated like any other text).
  """
  def country_name("in"), do: gettext("India")
  def country_name("es"), do: gettext("Spain")
  def country_name("us"), do: gettext("United States")
  def country_name("gb"), do: gettext("United Kingdom")
  def country_name("cn"), do: gettext("China")
  def country_name("de"), do: gettext("Germany")
  def country_name("jp"), do: gettext("Japan")
  def country_name("fr"), do: gettext("France")
  def country_name("it"), do: gettext("Italy")
  def country_name("br"), do: gettext("Brazil")
  def country_name("ca"), do: gettext("Canada")
  def country_name(code), do: String.upcase(code)

  # The flag of a country, from its two letters: regional indicator symbols, which the system draws as a flag.
  defp flag(code),
    do: for(<<char <- String.upcase(code)>>, into: "", do: <<0x1F1E6 + char - ?A::utf8>>)

  @doc """
  The language and country switch for a header: a globe and the current choice, which open a dialog that lists
  the countries as cards and, in each card, its languages. A choice posts to `/locale`, which remembers it and
  goes to the same page in the new locale (see `QuickSlipsWeb.LocaleController`).

  The buttons of the dialog are not inside the form: they name it with `form=`. The form takes the address of the
  page when it is submitted, and the dialog opens and closes through `data-dialog-open` and `data-dialog-close`
  (`assets/js/locale.ts`); without scripts the server reads the `Referer`.
  """
  attr :id, :string, default: "locale-menu"
  attr :locale, :map, required: true, doc: "the locale of the page, from `QuickSlips.Locales`"
  attr :on_dark, :boolean, default: false

  attr :compact, :boolean,
    default: false,
    doc: "show the choice in words on a very wide screen only (2xl), not from sm"

  def locale_menu(assigns) do
    ~H"""
    <button
      id={"#{@id}-trigger"}
      type="button"
      data-dialog-open={"#{@id}-dialog"}
      aria-haspopup="dialog"
      class={[
        "relative flex min-h-10 sm:min-h-9 items-center gap-x-1.5 rounded-full px-3 focus-visible:outline-2 focus-visible:outline-offset-2",
        !@on_dark &&
          "text-ink-muted hover:bg-surface-muted hover:text-ink focus-visible:outline-focus",
        @on_dark &&
          "text-on-sidebar/80 hover:bg-on-sidebar/10 hover:text-on-sidebar focus-visible:outline-on-sidebar"
      ]}
    >
      <span class="sr-only">{gettext("Language, Country & Currency")}</span>
      <.icon name="hero-globe-alt" class="size-5" />
      <span class={["hidden text-sm/6 font-medium", (@compact && "2xl:inline") || "sm:inline"]}>
        <span lang={@locale.language}>{@locale.name}</span>
        · {country_name(@locale.country)} · <.currency_label locale={@locale} />
      </span>
      <.icon
        name="hero-chevron-down"
        class={["hidden size-4 opacity-70", (@compact && "2xl:block") || "sm:block"]}
      />
    </button>
    <div id={@id}>
      <.locale_dialog id={@id} locale={@locale} />
    </div>
    <.locale_form id={"#{@id}-form"} />
    """
  end

  @doc """
  The same choice for the footer: a button with the current choice, which opens the same dialog. It posts like
  `locale_menu/1`.
  """
  attr :id, :string, default: "footer-locale"
  attr :locale, :map, required: true

  def locale_picker(assigns) do
    ~H"""
    <div id={@id}>
      <button
        id={"#{@id}-trigger"}
        type="button"
        data-dialog-open={"#{@id}-dialog"}
        aria-haspopup="dialog"
        class="inline-flex min-h-10 items-center gap-x-2 rounded-field px-2 text-sm/6 font-medium text-ink hover:bg-surface-muted focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-focus sm:min-h-9"
      >
        <.icon name="hero-globe-alt" class="size-5 text-ink-muted" />
        <span class="sr-only">{gettext("Language, Country & Currency")}:</span>
        <span lang={@locale.language}>{@locale.name}</span>
        · {country_name(@locale.country)} · <.currency_label locale={@locale} />
      </button>
      <.locale_dialog id={@id} locale={@locale} />
    </div>
    <.locale_form id={"#{@id}-form"} />
    """
  end

  # The dialog of both: a title, a close button, and a card for each country with its languages as links.
  attr :id, :string, required: true
  attr :locale, :map, required: true

  defp locale_dialog(assigns) do
    assigns =
      assigns
      |> assign(:groups, Locales.by_country())
      |> assign(:currencies, Regions.currencies())

    ~H"""
    <dialog
      id={"#{@id}-dialog"}
      aria-labelledby={"#{@id}-title"}
      data-backdrop-close
      data-locale-dialog
      class="m-auto max-h-[90vh] w-[calc(100%-2rem)] max-w-3xl overflow-hidden rounded-card border border-line bg-surface p-0 text-ink shadow-pop backdrop:bg-overlay"
    >
      <div class="flex max-h-[90vh] flex-col">
        <div class="flex items-center justify-between gap-x-3 border-b border-line px-5 py-3">
          <h2 id={"#{@id}-title"} class="flex items-center gap-x-2 text-base/6 font-semibold">
            <.icon name="hero-globe-alt" class="size-5 text-ink-muted" />
            {gettext("Language, Country & Currency")}
          </h2>
          <button
            type="button"
            data-dialog-close
            class="-mr-2 inline-flex size-9 items-center justify-center rounded-full text-ink-muted hover:bg-surface-muted hover:text-ink focus-visible:outline-2 focus-visible:outline-focus"
          >
            <span class="sr-only">{gettext("close")}</span>
            <.icon name="hero-x-mark" class="size-5" />
          </button>
        </div>
        <div class="space-y-5 overflow-y-auto p-4 sm:p-5">
          <section data-group="currency">
            <.dialog_heading id={"#{@id}-currency-heading"}>{gettext("Currency")}</.dialog_heading>
            <select
              id={"#{@id}-currency"}
              aria-labelledby={"#{@id}-currency-heading"}
              data-currency-select
              data-default={Regions.default_currency(@locale.country)}
              class="block w-full rounded-field border border-line-strong bg-surface px-2.5 py-1.5 text-sm text-ink focus:border-focus focus:outline-2 focus:-outline-offset-1 focus:outline-focus sm:max-w-xs"
            >
              <option
                :for={currency <- @currencies}
                value={currency["code"]}
                selected={currency["code"] == Regions.default_currency(@locale.country)}
              >
                {currency["code"]} {currency["symbol"]}
              </option>
            </select>
          </section>
          <section data-group="country-language">
            <.dialog_heading id={"#{@id}-countries-heading"}>
              {gettext("Country & Language")}
            </.dialog_heading>
            <div class="grid grid-cols-2 gap-3 lg:grid-cols-3">
              <div
                :for={{country, locales} <- @groups}
                role="group"
                aria-label={country_name(country)}
                class={[
                  "rounded-card border p-2",
                  if(country == @locale.country,
                    do: "border-primary bg-surface-muted",
                    else: "border-line"
                  )
                ]}
              >
                <p class="flex items-center gap-x-2 px-2 pt-1 pb-1.5 text-sm/6 font-semibold">
                  <span aria-hidden="true" class="text-lg/6">{flag(country)}</span>
                  {country_name(country)}
                </p>
                <button
                  :for={locale <- locales}
                  id={"#{@id}-#{locale.code}"}
                  type="submit"
                  form={"#{@id}-form"}
                  name="locale"
                  value={locale.code}
                  lang={locale.language}
                  aria-current={locale.code == @locale.code && "true"}
                  class="flex min-h-10 w-full cursor-pointer items-center gap-x-2 rounded-field px-2 text-left text-sm/6 text-ink transition-colors hover:bg-primary hover:text-on-primary focus-visible:bg-primary focus-visible:text-on-primary focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-focus aria-[current=true]:font-semibold aria-[current=true]:text-primary aria-[current=true]:hover:text-on-primary sm:min-h-9"
                >
                  {locale.name}
                  <.icon
                    name="hero-check"
                    class={["ml-auto size-4", locale.code != @locale.code && "opacity-0"]}
                  />
                </button>
              </div>
            </div>
          </section>
        </div>
      </div>
    </dialog>
    """
  end

  # A section heading of the dialog: the bar, the title and a hairline, as in the forms (`assets/js/bill/form.ts`).
  attr :id, :string, required: true
  slot :inner_block, required: true

  defp dialog_heading(assigns) do
    ~H"""
    <div class="mb-2.5 flex items-center gap-3">
      <h3
        id={@id}
        class="border-l-2 border-accent pl-2 text-xs font-semibold tracking-wider text-ink uppercase"
      >
        {render_slot(@inner_block)}
      </h3>
      <span class="h-px flex-1 bg-line"></span>
    </div>
    """
  end

  # The code of the currency in the switch. The server writes the country's own; the script of the page writes the
  # one the visitor chose (`locale.ts`), which is only in their browser.
  attr :locale, :map, required: true

  defp currency_label(assigns) do
    ~H"""
    <span data-currency-label data-default={Regions.default_currency(@locale.country)}>
      {Regions.default_currency(@locale.country)}
    </span>
    """
  end

  # The form that the locale buttons submit (see `locale_menu/1`). It has nothing to show.
  attr :id, :string, required: true

  defp locale_form(assigns) do
    ~H"""
    <.form for={%{}} id={@id} action={~p"/locale"} method="post" data-locale-form class="hidden">
      <input type="hidden" name="from" value="" />
    </.form>
    """
  end

  @doc "The avatar menu in the app header: who you are, Settings, Log out."
  attr :id, :string, default: "user-menu"
  attr :user, :map, required: true

  def user_menu(assigns) do
    ~H"""
    <el-dropdown id={@id} class="relative">
      <button
        id={"#{@id}-trigger"}
        type="button"
        class="relative flex min-h-10 sm:min-h-9 items-center gap-3 rounded-full pr-1 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-focus"
      >
        <span class="sr-only">{gettext("Open user menu")}</span>
        <.avatar initials={initials(@user)} />
        <span class="hidden 2xl:flex 2xl:items-center">
          <span class="text-sm/6 font-semibold text-ink">{display_name(@user)}</span>
          <.icon name="hero-chevron-down" class="ml-2 size-4 text-ink-faint" />
        </span>
      </button>
      <el-menu anchor="bottom end" popover class={["w-56", menu_class()]}>
        <div class="px-3 py-2">
          <p class="text-sm/6 font-semibold text-ink">{display_name(@user)}</p>
          <p class="truncate text-sm/6 text-ink-muted">{@user.email}</p>
        </div>
        <div class="border-t border-line pt-1">
          <.link id={"#{@id}-settings"} navigate={~p"/users/settings"} class={menu_item_class()}>
            <.icon name="hero-cog-6-tooth" class="size-5 text-ink-muted" /> {gettext("Settings")}
          </.link>
          <.link
            id={"#{@id}-logout"}
            href={~p"/users/log-out"}
            method="delete"
            class={menu_item_class()}
          >
            <.icon name="hero-arrow-right-start-on-rectangle" class="size-5 text-ink-muted" /> {gettext(
              "Log out"
            )}
          </.link>
        </div>
      </el-menu>
    </el-dropdown>
    """
  end

  defp display_name(user), do: if(user.name in [nil, ""], do: user.email, else: user.name)
end
