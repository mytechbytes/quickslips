defmodule QuickSlipsWeb.UserLive.LoginTest do
  use QuickSlipsWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import QuickSlips.AccountsFixtures
  import QuickSlips.TurnstileHelpers
  import Swoosh.TestAssertions

  describe "login page" do
    test "renders login page", %{conn: conn} do
      {:ok, _lv, html} = live(conn, ~p"/users/log-in")

      assert html =~ "Log in"
      assert html =~ "Sign up"
      assert html =~ "Email me a link"
    end
  end

  describe "user login - magic link" do
    test "sends magic link email when user exists", %{conn: conn} do
      user = user_fixture()

      {:ok, lv, _html} = live(conn, ~p"/users/log-in")
      pass_turnstile(lv)

      {:ok, _lv, html} =
        form(lv, "#login_form_magic", user: %{email: user.email})
        |> render_submit()
        |> follow_redirect(conn, ~p"/users/log-in")

      assert html =~ "If your email is in our system"
      assert html =~ "check your spam folder"

      assert QuickSlips.Repo.get_by!(Dwarpal.Accounts.UserToken, user_id: user.id).context ==
               "magic_link"

      assert_email_sent(to: {nil, user.email})
    end

    # The e-mail is in the language saved on the account (a person who signed up on the Hindi page has Hindi saved), as
    # the page the link is asked from does not decide it.
    test "sends the e-mail in the language saved on the account", %{conn: conn} do
      user = user_fixture()
      {:ok, _user} = Dwarpal.Accounts.update_user_profile(user, %{locale: "hi-in"})

      {:ok, lv, _html} = live(conn, ~p"/users/log-in")
      pass_turnstile(lv)

      lv
      |> form("#login_form_magic", user: %{email: user.email})
      |> render_submit()

      assert_email_sent(fn email ->
        email.to == [{"", user.email}] and email.subject == "आपका QuickSlips लॉग इन लिंक" and
          email.html_body =~ ~s(<html lang="hi") and email.text_body =~ "लॉग इन"
      end)
    end

    test "does not disclose if user is registered", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/users/log-in")
      pass_turnstile(lv)

      {:ok, _lv, html} =
        form(lv, "#login_form_magic", user: %{email: "idonotexist@example.com"})
        |> render_submit()
        |> follow_redirect(conn, ~p"/users/log-in")

      assert html =~ "If your email is in our system"

      refute_email_sent()
    end

    test "asks for the Turnstile check", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/users/log-in")

      assert has_element?(
               lv,
               "#login-turnstile[phx-hook=AuthTurnstile][phx-update=ignore][data-site-key=test]"
             )
    end

    test "sends nothing before the check is passed", %{conn: conn} do
      user = user_fixture()
      {:ok, lv, _html} = live(conn, ~p"/users/log-in")

      html = lv |> form("#login_form_magic", user: %{email: user.email}) |> render_submit()

      # The page stays, and says what is wrong
      assert html =~ "couldn&#39;t check that you are a person"
      refute_email_sent()
      assert QuickSlips.Repo.get_by(Dwarpal.Accounts.UserToken, user_id: user.id) == nil
    end

    test "sends nothing when Cloudflare says the visitor is not a person, and asks for a new check",
         %{
           conn: conn
         } do
      user = user_fixture()
      {:ok, lv, _html} = live(conn, ~p"/users/log-in")
      turnstile_says(lv, false)
      give_token(lv)

      html = lv |> form("#login_form_magic", user: %{email: user.email}) |> render_submit()

      assert html =~ "couldn&#39;t check that you are a person"
      assert_push_event(lv, "turnstile:reset", %{})
      refute_email_sent()
    end
  end

  describe "user login - password" do
    test "redirects if user logs in with valid credentials", %{conn: conn} do
      user = user_fixture()

      {:ok, lv, _html} = live(conn, ~p"/users/log-in")

      form =
        form(lv, "#login_form_password",
          user: %{email: user.email, password: valid_user_password(), remember_me: true}
        )

      conn = submit_form(form, conn)

      assert redirected_to(conn) == ~p"/users/settings"
    end

    test "redirects to login page with a flash error if credentials are invalid", %{
      conn: conn
    } do
      {:ok, lv, _html} = live(conn, ~p"/users/log-in")

      form =
        form(lv, "#login_form_password", user: %{email: "test@email.com", password: "123456"})

      render_submit(form, %{user: %{remember_me: true}})

      conn = follow_trigger_action(form, conn)
      assert Phoenix.Flash.get(conn.assigns.flash, :error) == "Invalid email or password"
      assert redirected_to(conn) == ~p"/users/log-in"
    end
  end

  describe "login navigation" do
    test "redirects to registration page when the Register button is clicked", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/users/log-in")

      {:ok, _login_live, login_html} =
        lv
        |> element("main a", "Sign up")
        |> render_click()
        |> follow_redirect(conn, ~p"/users/register")

      assert login_html =~ "Create your account"
    end
  end

  describe "a visitor who is already logged in" do
    setup %{conn: conn} do
      user = user_fixture()
      %{user: user, conn: log_in_user(conn, user)}
    end

    test "is sent to the settings page, not shown the log-in page", %{conn: conn} do
      assert {:error, {:redirect, %{to: "/users/settings"}}} = live(conn, ~p"/users/log-in")
    end

    test "is sent there by a live navigation too, which does not run the plugs", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/en-in")

      assert {:error, {:redirect, %{to: "/users/settings"}}} =
               live_redirect(lv, to: ~p"/users/log-in")
    end
  end
end
