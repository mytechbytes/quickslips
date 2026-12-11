defmodule QuickSlips.DwarpalConfigTest do
  # Release 3 adds Dwarpal and nothing uses it yet: the app boots with its config, and its tables are there, empty.
  use QuickSlips.DataCase, async: true

  @tables ~w(dwarpal_users dwarpal_user_tokens dwarpal_identities dwarpal_audit_events)

  describe "the config" do
    test "boots: it is valid, and Dwarpal has loaded it" do
      assert {:ok, config} = Dwarpal.Config.validate(Application.get_all_env(:dwarpal))
      assert config[:tenancy] == :none
      assert Dwarpal.Config.get(:tenancy) == :none
    end

    test "points at the repo, the endpoint, the mailer and the pubsub of the site" do
      assert Dwarpal.Config.get(:repo) == QuickSlips.Repo
      assert Dwarpal.Config.get(:endpoint) == QuickSlipsWeb.Endpoint
      assert Dwarpal.Config.get(:mailer) == QuickSlips.Mailer
      assert Dwarpal.Config.get(:pubsub) == QuickSlips.PubSub
    end

    test "has the sign-in rules of the site: 8 characters, the old bcrypt hashes, quiet sign-up" do
      assert Dwarpal.Config.get([:sign_in, :password, :min_length]) == 8

      assert Dwarpal.Config.get([:sign_in, :password, :legacy_hasher]) ==
               Dwarpal.LegacyHasher.Bcrypt

      assert Dwarpal.Config.get([:sign_in, :registration, :quiet]) == true
    end

    test "has Microsoft switched off, trusting personal accounts and reading the user name claim" do
      assert Dwarpal.Config.get([:sign_in, :microsoft, :enabled]) == false
      assert Dwarpal.Config.get([:sign_in, :microsoft, :trusted_tenants]) == [:personal]
      assert Dwarpal.Config.get([:sign_in, :microsoft, :email_claim]) == "preferred_username"
    end

    test "uses the adapters of the site for the captcha and the e-mails" do
      assert Dwarpal.Config.get([:captcha, :module]) == QuickSlips.TurnstileCaptcha
      assert Dwarpal.Config.get([:captcha, :param]) == "cf-turnstile-response"
      assert Dwarpal.Config.get([:email, :templates]) == QuickSlips.Emails
      assert Dwarpal.Config.get([:email, :hook]) == QuickSlips.MailHeaders
      assert {"QuickSlips", _address} = Dwarpal.Config.get([:email, :from])
    end

    test "keeps the cookie name of the site, the secure cookies of Dwarpal, and the page after the sign-in" do
      assert Dwarpal.Config.get([:auth, :remember_me_cookie]) ==
               "_quick_slips_web_user_remember_me"

      assert Dwarpal.Config.get([:auth, :secure_cookies]) == true
      assert Dwarpal.Config.get([:auth, :signed_in_path]) == "/users/settings"
    end

    test "offers the locales of the site, in the site's own codes, and the same default" do
      assert Dwarpal.Config.get([:profile, :locales]) ==
               Enum.map(QuickSlips.Locales.all(), & &1.code)

      assert Dwarpal.Config.get([:profile, :default_locale]) == QuickSlips.Locales.default().code
    end
  end

  describe "the tables" do
    test "exist, and are empty" do
      for table <- @tables do
        assert %{rows: [[0]]} = QuickSlips.Repo.query!("SELECT count(*) FROM #{table}")
      end
    end

    test "are the identity tables only: no tables of workspaces" do
      %{rows: rows} =
        QuickSlips.Repo.query!(
          "SELECT table_name FROM information_schema.tables WHERE table_schema = 'public' AND table_name LIKE 'dwarpal\\_%' ORDER BY 1"
        )

      assert List.flatten(rows) == Enum.sort(@tables)
    end

    test "the e-mail column is case-insensitive (the citext extension is there)" do
      %{rows: rows} =
        QuickSlips.Repo.query!("SELECT extname FROM pg_extension WHERE extname = 'citext'")

      assert rows == [["citext"]]
    end
  end
end
