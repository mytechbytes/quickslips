defmodule QuickSlipsWeb.UserLive.ForgotPasswordTest do
  # Not async: a test sets the rules of the rate limiters and Dwarpal's configuration, which belong to the whole
  # application.
  use QuickSlipsWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import QuickSlips.AccountsFixtures
  import QuickSlips.RateLimitHelpers
  import QuickSlips.SiteHelpers
  import QuickSlips.TurnstileHelpers
  import Swoosh.TestAssertions

  alias Dwarpal.Accounts.UserToken
  alias QuickSlips.Repo

  setup %{conn: conn} do
    # Each test comes from an address of its own, so that the counters of one cannot reach another.
    %{conn: %{conn | remote_ip: unique_ip()}}
  end

  defp ask(lv, email) do
    lv |> form("#reset_password_form", user: %{email: email}) |> render_submit()
  end

  describe "the page" do
    test "is reached from the log-in page", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/users/log-in")

      {:ok, _lv, html} =
        lv
        |> element("#forgot-password-link")
        |> render_click()
        |> follow_redirect(conn, ~p"/users/reset-password")

      assert html =~ "Forgot your password?"
    end

    test "renders the form, the check and a way back", %{conn: conn} do
      {:ok, lv, html} = live(conn, ~p"/users/reset-password")

      assert html =~ "Forgot your password?"
      assert has_element?(lv, "#reset_password_form input[type=email][name='user[email]']")

      assert has_element?(
               lv,
               "#reset-password-turnstile[phx-hook=AuthTurnstile][phx-update=ignore][data-site-key=test]"
             )

      assert has_element?(lv, ~s(main a[href="/users/log-in"]))
    end

    test "is open to a person who is signed in, and has their address filled in", %{conn: conn} do
      user = user_fixture()

      {:ok, lv, _html} = conn |> log_in_user(user) |> live(~p"/users/reset-password")

      assert has_element?(lv, ~s(#reset_password_form input[value="#{user.email}"]))
    end
  end

  describe "asking for the link" do
    test "sends the e-mail with the link, and says only that it may arrive", %{conn: conn} do
      user = user_fixture()
      {:ok, lv, _html} = live(conn, ~p"/users/reset-password")
      pass_turnstile(lv)

      {:ok, _lv, html} =
        lv
        |> form("#reset_password_form", user: %{email: user.email})
        |> render_submit()
        |> follow_redirect(conn, ~p"/users/log-in")

      assert html =~ "If your email is in our system"
      assert html =~ "check your spam folder"

      assert Repo.get_by!(UserToken, user_id: user.id).context == "reset_password"

      assert_email_sent(fn email ->
        email.to == [{"", user.email}] and email.text_body =~ "/users/reset-password/"
      end)
    end

    test "gives the same answer for an address that has no account, and sends nothing", %{
      conn: conn
    } do
      answer = fn email ->
        {:ok, lv, _html} = live(conn, ~p"/users/reset-password")
        pass_turnstile(lv)

        {:ok, _lv, html} =
          lv
          |> form("#reset_password_form", user: %{email: email})
          |> render_submit()
          |> follow_redirect(conn, ~p"/users/log-in")

        [sentence] = Regex.run(~r/If your email is in our system.*?spam folder\./s, html)
        sentence
      end

      known = user_fixture()
      assert answer.(known.email) == answer.(unique_user_email())

      # One e-mail went out: to the person who has the account
      assert_email_sent(to: {"", known.email})
      refute_email_sent()
    end

    test "sends the person who is signed in back to the settings", %{conn: conn} do
      user = user_fixture()
      {:ok, lv, _html} = conn |> log_in_user(user) |> live(~p"/users/reset-password")
      pass_turnstile(lv)

      lv |> form("#reset_password_form", user: %{email: user.email}) |> render_submit()

      assert_redirect(lv, ~p"/users/settings")
    end

    test "sends nothing before the check is passed", %{conn: conn} do
      user = user_fixture()
      {:ok, lv, _html} = live(conn, ~p"/users/reset-password")

      html = ask(lv, user.email)

      assert html =~ "couldn&#39;t check that you are a person"
      refute_email_sent()
      assert Repo.get_by(UserToken, user_id: user.id) == nil
    end

    test "sends nothing when Cloudflare says the visitor is not a person, and asks for a new check",
         %{conn: conn} do
      user = user_fixture()
      {:ok, lv, _html} = live(conn, ~p"/users/reset-password")
      turnstile_says(lv, false)
      give_token(lv)

      html = ask(lv, user.email)

      assert html =~ "couldn&#39;t check that you are a person"
      assert_push_event(lv, "turnstile:reset", %{})
      refute_email_sent()
    end

    test "is refused when the site's count of e-mails is over, for any address", %{conn: conn} do
      put_limit(:mail_email, 1, 3600)
      email = unique_user_email()
      {:ok, lv, _html} = live(conn, ~p"/users/reset-password")
      pass_turnstile(lv)

      lv |> form("#reset_password_form", user: %{email: email}) |> render_submit()
      assert_redirect(lv, ~p"/users/log-in")

      {:ok, lv, _html} = live(conn, ~p"/users/reset-password")
      pass_turnstile(lv)
      html = ask(lv, email)

      assert html =~ "Too many e-mails were asked for"
    end

    test "is refused when Dwarpal's own limit of reset requests is over, with the same words for an unknown address",
         %{conn: conn} do
      put_dwarpal(:rate_limits, reset_password: {1, :minute})
      user = user_fixture()

      for email <- [user.email, unique_user_email()] do
        # (each from an address of its own: the limit counts the address of the visitor too)
        conn = %{conn | remote_ip: unique_ip()}
        {:ok, lv, _html} = live(conn, ~p"/users/reset-password")
        pass_turnstile(lv)
        lv |> form("#reset_password_form", user: %{email: email}) |> render_submit()
        assert_redirect(lv, ~p"/users/log-in")

        # The same address, at once, a second time
        {:ok, lv, _html} = live(conn, ~p"/users/reset-password")
        pass_turnstile(lv)
        assert ask(lv, email) =~ "Too many e-mails were asked for"
      end
    end
  end
end
