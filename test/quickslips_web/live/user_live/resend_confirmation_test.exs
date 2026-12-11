defmodule QuickSlipsWeb.UserLive.ResendConfirmationTest do
  # Not async: a test sets the rules of the rate limiters and Dwarpal's configuration, which belong to the whole
  # application.
  use QuickSlipsWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import QuickSlips.AccountsFixtures
  import QuickSlips.RateLimitHelpers
  import QuickSlips.SiteHelpers
  import QuickSlips.TurnstileHelpers
  import Swoosh.TestAssertions

  alias Dwarpal.Accounts
  alias Dwarpal.Accounts.UserToken
  alias QuickSlips.Repo

  setup %{conn: conn} do
    %{conn: %{conn | remote_ip: unique_ip()}}
  end

  defp ask(lv, email),
    do: lv |> form("#resend_confirmation_form", user: %{email: email}) |> render_submit()

  # What the page says after an address was asked for, with the address itself taken out.
  defp answer(conn, email) do
    {:ok, lv, _html} = live(conn, ~p"/users/confirm")
    pass_turnstile(lv)

    {:ok, _lv, html} =
      lv
      |> form("#resend_confirmation_form", user: %{email: email})
      |> render_submit()
      |> follow_redirect(conn, ~p"/users/log-in")

    [sentence] = Regex.run(~r/If your email is in our system.*?spam folder\./s, html)
    sentence
  end

  describe "the page" do
    test "renders the form, the check and a way back", %{conn: conn} do
      {:ok, lv, html} = live(conn, ~p"/users/confirm")

      assert html =~ "Confirm your email address"
      assert has_element?(lv, "#resend_confirmation_form input[type=email][name='user[email]']")

      assert has_element?(
               lv,
               "#resend-confirmation-turnstile[phx-hook=AuthTurnstile][data-site-key=test]"
             )

      assert has_element?(lv, ~s(main a[href="/users/log-in"]))
    end

    test "is open to a person who is signed in, and has their address filled in", %{conn: conn} do
      user = unconfirmed_user_fixture()

      {:ok, lv, _html} = conn |> log_in_user(user) |> live(~p"/users/confirm")

      assert has_element?(lv, ~s(#resend_confirmation_form input[value="#{user.email}"]))
    end

    test "is reached from the settings page of an account that has not confirmed", %{conn: conn} do
      user = unconfirmed_user_fixture()
      {:ok, lv, _html} = conn |> log_in_user(user) |> live(~p"/users/settings")

      {:ok, _lv, html} =
        lv
        |> element("#resend-confirmation-link")
        |> render_click()
        |> follow_redirect(conn |> log_in_user(user), ~p"/users/confirm")

      assert html =~ "Confirm your email address"
    end
  end

  describe "asking for the e-mail" do
    test "sends a new link to an address that has not confirmed", %{conn: conn} do
      user = unconfirmed_user_fixture()
      {:ok, lv, _html} = live(conn, ~p"/users/confirm")
      pass_turnstile(lv)

      {:ok, _lv, html} = ask(lv, user.email) |> follow_redirect(conn, ~p"/users/log-in")

      assert html =~ "If your email is in our system and not confirmed yet"
      assert Repo.get_by!(UserToken, user_id: user.id).context == "confirm"

      assert_email_sent(fn email ->
        email.to == [{"", user.email}] and email.text_body =~ "/users/confirm/"
      end)
    end

    test "says the same, word for word, of an address with no account and of one that is confirmed",
         %{conn: conn} do
      unconfirmed = unconfirmed_user_fixture()
      confirmed = user_fixture()

      sentence = answer(conn, unconfirmed.email)
      assert answer(conn, confirmed.email) == sentence
      assert answer(conn, unique_user_email()) == sentence

      # Only the one that was not confirmed got an e-mail
      assert_email_sent(to: {"", unconfirmed.email})
      refute_email_sent()
      assert Repo.get_by(UserToken, user_id: confirmed.id) == nil
    end

    test "sends nothing before the check is passed", %{conn: conn} do
      user = unconfirmed_user_fixture()
      {:ok, lv, _html} = live(conn, ~p"/users/confirm")

      html = ask(lv, user.email)

      assert html =~ "couldn&#39;t check that you are a person"
      refute_email_sent()
      assert Repo.get_by(UserToken, user_id: user.id) == nil
    end

    test "sends nothing when Cloudflare says the visitor is not a person, and asks for a new check",
         %{conn: conn} do
      user = unconfirmed_user_fixture()
      {:ok, lv, _html} = live(conn, ~p"/users/confirm")
      turnstile_says(lv, false)
      give_token(lv)

      html = ask(lv, user.email)

      assert html =~ "couldn&#39;t check that you are a person"
      assert_push_event(lv, "turnstile:reset", %{})
      refute_email_sent()
    end

    test "is refused when the site's count of e-mails is over", %{conn: conn} do
      put_limit(:mail_email, 1, 3600)
      user = unconfirmed_user_fixture()

      assert answer(conn, user.email) =~ "If your email"

      {:ok, lv, _html} = live(conn, ~p"/users/confirm")
      pass_turnstile(lv)

      assert ask(lv, user.email) =~ "Too many e-mails were asked for"
    end

    test "is refused when Dwarpal's limit of link requests is over, with the same words whoever the address is",
         %{conn: conn} do
      put_dwarpal(:rate_limits, magic_link: {1, :minute})

      for email <- [unconfirmed_user_fixture().email, unique_user_email()] do
        conn = %{conn | remote_ip: unique_ip()}
        assert answer(conn, email) =~ "If your email"

        {:ok, lv, _html} = live(conn, ~p"/users/confirm")
        pass_turnstile(lv)
        assert ask(lv, email) =~ "Too many e-mails were asked for"
      end
    end

    test "sends the person who is signed in back to the settings", %{conn: conn} do
      user = unconfirmed_user_fixture()
      {:ok, lv, _html} = conn |> log_in_user(user) |> live(~p"/users/confirm")
      pass_turnstile(lv)

      ask(lv, user.email)

      assert_redirect(lv, ~p"/users/settings")
    end
  end
end
