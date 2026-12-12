import Config

# Only in tests, remove the complexity from the password hashing algorithm
config :bcrypt_elixir, :log_rounds, 1
config :argon2_elixir, t_cost: 1, m_cost: 8

# Dwarpal's brakes out of reach of the tests (they all come from one address).
config :dwarpal,
  rate_limits: [
    sign_in: {1_000_000, :minute},
    magic_link: {1_000_000, :minute},
    reset_password: {1_000_000, :minute}
  ]

# E-mails are sent in the test's own process, so a test can read them (Swoosh.TestAssertions).
config :dwarpal, email: [async: false]

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :quickslips, QuickSlips.Repo,
  username: "postgres",
  password: "postgres",
  hostname: "localhost",
  database: "quickslips_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :quickslips, QuickSlipsWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "idSIpwhWYs/S87lWEcddTU2SEGgRnZltcF3HdMJff1oJBWnhfiOFJWb3cuUcPSpm",
  server: false

# In test we don't send emails
config :quickslips, QuickSlips.Mailer, adapter: Swoosh.Adapters.Test

# limits of quota for downloads PDF
config :quickslips, :quota, anonymous: 2, user: 3, ip: 5

# The brakes of QuickSlips.RateLimit are out of reach in the tests: they all come from one address, and the counters
# are shared by every test. A test of a brake sets the rule it needs and puts it back (see RateLimitCase).
config :quickslips, :rate_limits,
  generate: {1_000_000, 60},
  api: {1_000_000, 60},
  login_ip: {1_000_000, 900},
  login_email: {1_000_000, 900},
  login_captcha: {1_000_000, 900},
  mail_ip: {1_000_000, 3600},
  mail_email: {1_000_000, 3600},
  mail_all: {1_000_000, 3600}

# Pictures uploaded by the tests go here, outside the project. The tests remove what they store.
config :quickslips, :uploads_dir, Path.join(System.tmp_dir!(), "quickslips-test-uploads")

# No contact address unless a test sets one (QuickSlips.SiteHelpers)
config :quickslips, :contact_email, nil

# turnstile
config :quickslips, :turnstile, site_key: "test", secret_key: "test"
config :quickslips, :turnstile_req_options, plug: {Req.Test, QuickSlips.Turnstile}

# Google and Microsoft sign-in are on in the tests, answered by Dwarpal's fake strategy (no network); a test says who
# the provider reports with `Dwarpal.TestHelpers.stub_oauth_user/1`.
config :dwarpal,
  sign_in: [
    google: [enabled: true, strategy: Dwarpal.Test.FakeStrategy],
    microsoft: [enabled: true, strategy: Dwarpal.Test.FakeStrategy]
  ],
  google: [client_id: "test-google-client-id", client_secret: "test-google-client-secret"],
  microsoft: [
    client_id: "test-microsoft-client-id",
    client_secret: "test-microsoft-client-secret"
  ]

# Disable swoosh api client as it is only required for production adapters
config :swoosh, :api_client, false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

# The support link and banner are off in the tests that do not look for them.
config :quickslips, :support_url, nil
config :quickslips, :support_url_in, nil

# No daily pruning of the audit log in the tests; a test of it starts its own process (test/quickslips/audit_pruner_test.exs).
config :quickslips, QuickSlips.AuditPruner, enabled: false
