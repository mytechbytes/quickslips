# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :quickslips, :scopes,
  user: [
    default: true,
    module: QuickSlips.Accounts.Scope,
    assign_key: :current_scope,
    access_path: [:user, :id],
    schema_key: :user_id,
    schema_type: :id,
    schema_table: :users,
    test_data_fixture: QuickSlips.AccountsFixtures,
    test_setup_helper: :register_and_log_in_user
  ]

config :quickslips,
  namespace: QuickSlips,
  ecto_repos: [QuickSlips.Repo],
  generators: [timestamp_type: :utc_datetime]

# Configure the endpoint
config :quickslips, QuickSlipsWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: QuickSlipsWeb.ErrorHTML, json: QuickSlipsWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: QuickSlips.PubSub,
  live_view: [signing_salt: "Z2og3Y34"]

# Configure LiveView
config :phoenix_live_view,
  # the attribute set on all root tags. Used for Phoenix.LiveView.ColocatedCSS.
  root_tag_attribute: "phx-r"

# Configure the mailer
#
# By default it uses the "Local" adapter which stores the emails
# locally. You can see the emails in your browser, at "/dev/mailbox".
#
# For production it's recommended to configure a different adapter
# at the `config/runtime.exs`.
config :quickslips, QuickSlips.Mailer, adapter: Swoosh.Adapters.Local

# The From address of every email. Production sets it from the MAIL_FROM environment variable.
config :quickslips, :mail_from, "no-reply@mytechbytes.in"

# Dwarpal: sign-in, accounts, sessions, mail of the accounts and the admin role (`QuickSlips.Auth` is the one place of
# the site that reads its scope). Google and Microsoft are switched on from the environment, when their keys exist
# (config/runtime.exs).
# `profile.locales` is the list of `QuickSlips.Locales` (the config is read before that module exists, so it is written
# out here; a test keeps the two equal). The e-mail sender is the one of the site (`MAIL_FROM` in production, see
# config/runtime.exs). Cookies stay `secure` (Dwarpal's default): only config/dev.exs turns that off, for HTTP.
config :dwarpal,
  repo: QuickSlips.Repo,
  endpoint: QuickSlipsWeb.Endpoint,
  mailer: QuickSlips.Mailer,
  pubsub: QuickSlips.PubSub,
  tenancy: :none,
  sign_in: [
    password: [min_length: 8, legacy_hasher: Dwarpal.LegacyHasher.Bcrypt],
    registration: [quiet: true],
    # Personal Microsoft accounts only are trusted for the address (its sign-in name, which is the account's own address).
    # Switched on from the environment variables when the keys exist (config/runtime.exs).
    microsoft: [enabled: false, trusted_tenants: [:personal], email_claim: "preferred_username"]
  ],
  # The audit log of security events keeps the IP address of the sign-in events (the privacy page says so) and is pruned
  # by QuickSlips.AuditPruner after `:audit_retention_days`.
  audit: [enabled: true, store_ip: true],
  captcha: [module: QuickSlips.TurnstileCaptcha, param: "cf-turnstile-response"],
  email: [
    from: {"QuickSlips", "no-reply@mytechbytes.in"},
    templates: QuickSlips.Emails,
    hook: QuickSlips.MailHeaders,
    async: true
  ],
  profile: [
    locales: ~w(en-in hi-in es-es en-us zh-cn de-de ja-jp en-gb fr-fr it-it pt-br en-ca fr-ca),
    default_locale: "en-in"
  ],
  # How long a log-in lasts: 14 days, with or without "stay logged in" (it was 14 days before Dwarpal, whose own default
  # for "stay logged in" is 60). The privacy page says 14 days: change it there too (a test keeps the two equal).
  session: [ttl_days: 14, remember_me_days: 14],
  auth: [
    remember_me_cookie: "_quick_slips_web_user_remember_me",
    signed_in_path: "/users/settings"
  ],
  # Per address and per e-mail, a minute at a time. Dwarpal's own 5 and 3 are tight for people on a shared mobile
  # network; revisit with real numbers.
  rate_limits: [sign_in: {10, :minute}, magic_link: {5, :minute}]

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  quickslips: [
    args:
      ~w(js/app.js js/preview_worker.ts --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.3.3",
  quickslips: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

config :quickslips, :typst_bin, "typst"

# Where people can support the site (the "Keep QuickSlips free" banner and the footer link); `nil` hides both.
config :quickslips, :support_url, "https://buymeacoffee.com/mytechbytes"

# The page for India (rupees, UPI), if it has one of its own; India uses the page above until then.
config :quickslips, :support_url_in, nil

# How long the events of the audit log (sign-ins, wrong passwords, changes of password, sessions) are kept, in days, and
# when `QuickSlips.AuditPruner` deletes the older ones: first run 5 minutes after the start, then every day, each time
# up to 15 minutes later by chance. The privacy page says 180 days: change it there too.
config :quickslips, :audit_retention_days, 180

config :quickslips, QuickSlips.AuditPruner,
  enabled: true,
  first_run_seconds: 300,
  interval_seconds: 86_400,
  jitter_seconds: 900

# limits of quota for downloads PDF
config :quickslips, :quota, anonymous: 2, user: 10, ip: 20

# What is done with the Content-Security-Policy of the pages (`QuickSlipsWeb.ContentSecurityPolicy`): `:enforce` (the
# browser refuses what the policy does not list), `:report_only` (it only says so in its console) or `:off`. The
# development machine only reports (config/dev.exs); `CSP_MODE` sets it when the app starts (config/runtime.exs).
config :quickslips, :csp, :enforce

# The Cross-Origin-Opener-Policy of every response (`QuickSlipsWeb.Plugs.SecurityHeaders`): `"same-origin"`, `"same-origin-allow-popups"`,
# `"unsafe-none"`, or `nil` for no header. `CROSS_ORIGIN_OPENER_POLICY` sets it when the app starts (config/runtime.exs).
config :quickslips, :cross_origin_opener_policy, "same-origin"

# Messages of the contact form in a day: for one logged-in user and for the whole site (a mailbox can be flooded), and
# the confirmations that one address may be sent (it may not be the sender's). Everybody passes the Turnstile check
# as well.
config :quickslips, :contact_limits, user: 5, all: 100, to: 3

# Upload directory
config :quickslips, :uploads_dir, Path.expand("../priv/uploads", __DIR__)

# Error tracking (Task 7.8). Errors are kept in our own Postgres, with no third party. What may be stored
# and what is not worth storing are decided by QuickSlips.ErrorFilter and QuickSlips.ErrorIgnorer.
config :error_tracker,
  repo: QuickSlips.Repo,
  otp_app: :quickslips,
  filter: QuickSlips.ErrorFilter,
  ignorer: QuickSlips.ErrorIgnorer,
  # Errors you mark as resolved in the dashboard are deleted after a day.
  plugins: [ErrorTracker.Plugins.Pruner]

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
