defmodule QuickSlipsWeb.UserOAuthControllerTest do
  # Whether a provider is on is a setting of the whole application, so these tests run one at a time. The provider is
  # answered by Dwarpal's fake strategy (see `config/test.exs`): no network is used, and the test says who it reports.
  use QuickSlipsWeb.ConnCase, async: false

  import Dwarpal.TestHelpers, only: [stub_oauth_user: 1, oauth_claims: 1]
  import QuickSlips.AccountsFixtures
  import QuickSlips.SiteHelpers
  import Swoosh.TestAssertions

  alias Dwarpal.{Accounts, Identities}
  alias Dwarpal.Accounts.User
  alias QuickSlips.Repo

  # The `tid` of Microsoft's personal accounts (outlook.com, hotmail.com, live.com): the only tenant the site trusts for
  # the address.
  @personal_tenant "9188040d-6c67-4c5b-b112-36a3c8acb7d6"
  @work_tenant "11111111-2222-3333-4444-555555555555"

  # The whole way there and back: the visitor is sent to the provider, then the provider sends them to the callback.
  defp via_provider(conn, provider) do
    started = get(conn, "/auth/#{provider}")
    assert redirected_to(started, 302) =~ "provider.test/authorize"

    started
    |> recycle()
    |> get("/auth/#{provider}/callback", %{"state" => "fake-state", "code" => "abc"})
  end

  defp microsoft_claims(email, tid \\ @personal_tenant) do
    oauth_claims(%{
      "email" => email,
      "preferred_username" => email,
      "email_verified" => false,
      "tid" => tid,
      "name" => "Maria Silva"
    })
  end

  defp flash(conn, kind), do: Phoenix.Flash.get(conn.assigns.flash, kind)

  describe "GET /auth/:provider" do
    test "sends the visitor to the provider", %{conn: conn} do
      conn = get(conn, ~p"/auth/google")

      uri = conn |> redirected_to(302) |> URI.parse()
      query = URI.decode_query(uri.query)

      assert uri.host == "provider.test"
      assert query["client_id"] == "test-google-client-id"
      assert query["redirect_uri"] =~ "/auth/google/callback"
      assert query["state"] == "fake-state"
    end

    test "is not there while the provider is off, so nobody lands on an error page of the provider's",
         %{conn: conn} do
      put_provider_enabled(:microsoft, false)

      assert text_response(get(conn, ~p"/auth/microsoft"), 404) == "Unknown login provider"

      assert text_response(get(conn, ~p"/auth/microsoft/callback"), 404) ==
               "Unknown login provider"
    end

    test "an unknown provider is a 404", %{conn: conn} do
      assert text_response(get(conn, "/auth/twitter"), 404) == "Unknown login provider"
      assert text_response(get(conn, "/auth/twitter/callback"), 404) == "Unknown login provider"
    end

    test "Google is not affected by Microsoft being off", %{conn: conn} do
      put_provider_enabled(:microsoft, false)

      assert redirected_to(get(conn, ~p"/auth/google"), 302) =~ "provider.test"
    end

    test "linking needs a visitor who is logged in", %{conn: conn} do
      conn = get(conn, "/auth/google?intent=link")

      assert redirected_to(conn) == ~p"/users/log-in"
      assert flash(conn, :error) == "Log in first to link an account."
    end
  end

  describe "the callback of Google" do
    test "signs a new person in, and creates their account", %{conn: conn} do
      claims = oauth_claims(%{"email" => "Gina@Example.com", "name" => "Gina Person"})
      stub_oauth_user(claims)

      conn = via_provider(conn, "google")

      assert redirected_to(conn) == ~p"/users/settings"
      assert get_session(conn, :user_token)
      assert flash(conn, :info) == "Welcome!"

      user = Accounts.get_user_by_email("gina@example.com")
      assert user.confirmed_at
      assert [%{provider: "google", provider_uid: uid}] = Identities.list_identities(user)
      assert uid == claims["sub"]
    end

    test "is remembered on this device, as the sign-in with a provider always was", %{conn: conn} do
      stub_oauth_user(oauth_claims(%{}))

      assert via_provider(conn, "google").resp_cookies["_quick_slips_web_user_remember_me"]
    end

    test "signs in the person whose account has the same address, and does not make another", %{
      conn: conn
    } do
      existing = user_fixture()
      stub_oauth_user(oauth_claims(%{"email" => existing.email}))

      conn = via_provider(conn, "google")

      assert get_session(conn, :user_token)
      assert Repo.aggregate(User, :count) == 1
      assert [%{provider: "google"}] = Identities.list_identities(existing)
    end

    test "signs in an account that was linked before, by the provider's own id", %{conn: conn} do
      claims = oauth_claims(%{})
      stub_oauth_user(claims)
      first = via_provider(conn, "google")
      assert get_session(first, :user_token)

      # The person changed the address at the provider: the provider's id is what is matched
      stub_oauth_user(Map.put(claims, "email", "another@example.com"))
      second = via_provider(build_conn(), "google")

      assert get_session(second, :user_token)
      assert Repo.aggregate(User, :count) == 1
    end

    test "does not sign anybody in to an existing account on an address the provider does not vouch for",
         %{conn: conn} do
      existing = user_fixture()
      stub_oauth_user(oauth_claims(%{"email" => existing.email, "email_verified" => false}))

      conn = via_provider(conn, "google")

      refute get_session(conn, :user_token)
      assert redirected_to(conn) == ~p"/users/log-in"
      assert flash(conn, :info) =~ "already exists. Log in to it"
      assert flash(conn, :email) == existing.email
      assert Identities.list_identities(existing) == []
    end

    test "a new account on an address the provider does not vouch for gets the confirmation e-mail",
         %{conn: conn} do
      email = unique_user_email()
      stub_oauth_user(oauth_claims(%{"email" => email, "email_verified" => false}))

      conn = via_provider(conn, "google")

      assert get_session(conn, :user_token)
      refute Accounts.get_user_by_email(email).confirmed_at
      assert_email_sent(fn sent -> sent.text_body =~ "/users/confirm/" end)
    end

    test "turns away a provider that gave no address", %{conn: conn} do
      stub_oauth_user(%{"sub" => "no-email"})

      conn = via_provider(conn, "google")

      assert redirected_to(conn) == ~p"/users/log-in"
      refute get_session(conn, :user_token)
      assert flash(conn, :error) =~ "did not share an email address"
      assert Repo.aggregate(User, :count) == 0
    end

    test "says so when the answer of the provider is a failure (the visitor said no)", %{
      conn: conn
    } do
      stub_oauth_user({:error, :access_denied})

      conn = via_provider(conn, "google")

      assert redirected_to(conn) == ~p"/users/log-in"
      refute get_session(conn, :user_token)
      assert flash(conn, :error) =~ "could not sign you in with that provider"
    end

    test "turns away an answer that was not asked for: no state of ours", %{conn: conn} do
      stub_oauth_user(oauth_claims(%{}))

      conn = get(conn, "/auth/google/callback", %{"state" => "fake-state", "code" => "abc"})

      refute get_session(conn, :user_token)
      assert redirected_to(conn) == ~p"/users/log-in"
      assert flash(conn, :error) =~ "took too long or was started elsewhere"
    end

    test "turns away a forged state", %{conn: conn} do
      stub_oauth_user(oauth_claims(%{}))

      conn =
        conn
        |> get("/auth/google")
        |> recycle()
        |> get("/auth/google/callback", %{"state" => "forged", "code" => "abc"})

      refute get_session(conn, :user_token)
      assert flash(conn, :error) =~ "could not sign you in"
    end
  end

  describe "the callback of Microsoft" do
    test "signs a new person in, with the sign-in name as the address", %{conn: conn} do
      claims = microsoft_claims("Maria.Silva@Outlook.com")
      stub_oauth_user(claims)

      conn = via_provider(conn, "microsoft")

      assert get_session(conn, :user_token)
      user = Accounts.get_user_by_email("maria.silva@outlook.com")
      assert user.confirmed_at
      assert [%{provider: "microsoft"}] = Identities.list_identities(user)
    end

    test "a personal account is trusted for the address: it signs in to the account that has it",
         %{conn: conn} do
      existing = user_fixture()
      stub_oauth_user(microsoft_claims(existing.email))

      conn = via_provider(conn, "microsoft")

      assert get_session(conn, :user_token)
      assert Repo.aggregate(User, :count) == 1
      assert [%{provider: "microsoft"}] = Identities.list_identities(existing)
    end

    test "a work or school account is not: it must log in to the account first", %{conn: conn} do
      existing = user_fixture()
      stub_oauth_user(microsoft_claims(existing.email, @work_tenant))

      conn = via_provider(conn, "microsoft")

      refute get_session(conn, :user_token)
      assert redirected_to(conn) == ~p"/users/log-in"
      assert flash(conn, :info) =~ "already exists"
      assert Identities.list_identities(existing) == []
    end

    # The site used to turn these away. Dwarpal takes the sign-in name as the address, and a name from a work tenant is not
    # trusted, so the account it makes is not confirmed (it cannot be used to enter somebody else's account either).
    test "a guest account of a work tenant makes an account that is not confirmed", %{conn: conn} do
      guest = "maria_gmail.com#EXT#@firm.onmicrosoft.com"
      stub_oauth_user(microsoft_claims(guest, @work_tenant))

      conn = via_provider(conn, "microsoft")

      assert get_session(conn, :user_token)
      refute Accounts.get_user_by_email(guest).confirmed_at
    end
  end

  describe "linking a provider to the account of a visitor who is logged in" do
    test "adds the provider and goes back to the settings", %{conn: conn} do
      user = user_fixture()
      claims = oauth_claims(%{"email" => unique_user_email()})
      stub_oauth_user(claims)
      conn = log_in_user(conn, user)

      started = get(conn, "/auth/google?intent=link")
      assert redirected_to(started, 302) =~ "provider.test"

      done =
        started
        |> recycle()
        |> get("/auth/google/callback", %{"state" => "fake-state", "code" => "abc"})

      assert redirected_to(done) == ~p"/users/settings"
      assert flash(done, :info) == "Google account linked."
      assert [%{provider: "google"}] = Identities.list_identities(user)
    end

    test "refuses a provider account that belongs to somebody else", %{conn: conn} do
      claims = oauth_claims(%{})
      stub_oauth_user(claims)
      owner = Accounts.get_user_by_email(claims["email"]) || elem(first_sign_in(claims), 1)
      other = user_fixture()

      conn = log_in_user(conn, other)
      started = get(conn, "/auth/google?intent=link")

      done =
        started
        |> recycle()
        |> get("/auth/google/callback", %{"state" => "fake-state", "code" => "abc"})

      assert redirected_to(done) == ~p"/users/settings"
      assert flash(done, :error) == "That account is already linked to another user."
      assert Identities.list_identities(other) == []
      assert [%{provider: "google"}] = Identities.list_identities(owner)
    end
  end

  defp first_sign_in(_claims) do
    conn = via_provider(build_conn(), "google")
    {conn, Accounts.get_user_by_session_token(get_session(conn, :user_token))}
  end
end
