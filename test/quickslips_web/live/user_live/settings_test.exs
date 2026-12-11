defmodule QuickSlipsWeb.UserLive.SettingsTest do
  use QuickSlipsWeb.ConnCase, async: true

  alias Dwarpal.Accounts
  import Phoenix.LiveViewTest
  import QuickSlips.AccountsFixtures
  import QuickSlips.RateLimitHelpers
  import Swoosh.TestAssertions

  setup %{conn: conn} do
    %{conn: %{conn | remote_ip: unique_ip()}}
  end

  # The token of the e-mail that confirms the new address of `user`.
  defp change_email_token(user, new_email) do
    {:ok, ^new_email} =
      Accounts.request_user_email_change(
        user,
        valid_user_password(),
        %{email: new_email},
        &"[TOKEN]#{&1}[TOKEN]"
      )

    assert_received {:email, %{to: [{_name, ^new_email}]} = email}
    [_, token | _] = String.split(email.text_body, "[TOKEN]")
    token
  end

  describe "Settings page" do
    test "renders settings page", %{conn: conn} do
      {:ok, _lv, html} =
        conn
        |> log_in_user(user_fixture())
        |> live(~p"/users/settings")

      assert html =~ "Change Email"
      assert html =~ "Save Password"
    end

    test "redirects if user is not logged in", %{conn: conn} do
      assert {:error, redirect} = live(conn, ~p"/users/settings")

      assert {:redirect, %{to: path, flash: flash}} = redirect
      assert path == ~p"/users/log-in"
      assert %{"error" => "You must log in to access this page."} = flash
    end

    test "is not asked to log in again, however long ago the log-in was", %{conn: conn} do
      user = user_fixture()
      token = Accounts.generate_user_session_token(user)
      offset_user_token(Dwarpal.Accounts.UserToken.hash(token), -2, :day)

      conn = conn |> init_test_session(%{}) |> put_session(:user_token, token)

      assert {:ok, _lv, _html} = live(conn, ~p"/users/settings")
    end

    test "tells an account that has not confirmed its address, and where to ask for the link", %{
      conn: conn
    } do
      {:ok, lv, _html} =
        conn |> log_in_user(unconfirmed_user_fixture()) |> live(~p"/users/settings")

      assert has_element?(lv, "#unconfirmed-notice")
      assert has_element?(lv, ~s(#unconfirmed-notice a[href="/users/confirm"]))
    end

    test "says nothing of the confirmation to an account that has confirmed", %{conn: conn} do
      {:ok, lv, _html} = conn |> log_in_user(user_fixture()) |> live(~p"/users/settings")

      refute has_element?(lv, "#unconfirmed-notice")
    end

    test "sends a person who cannot remember the password to ask for a link", %{conn: conn} do
      {:ok, lv, _html} = conn |> log_in_user(user_fixture()) |> live(~p"/users/settings")

      assert has_element?(
               lv,
               ~s(section[aria-labelledby=password-title] a#forgot-password-link[href="/users/reset-password"])
             )
    end

    test "has no forgotten-password link for an account that has no password", %{conn: conn} do
      {:ok, lv, _html} =
        conn |> log_in_user(unconfirmed_passwordless_user_fixture()) |> live(~p"/users/settings")

      refute has_element?(lv, "#forgot-password-link")
    end

    test "asks for the current password only of an account that has one", %{conn: conn} do
      with_password = user_fixture()
      without_password = unconfirmed_passwordless_user_fixture()

      {:ok, lv, _html} = conn |> log_in_user(with_password) |> live(~p"/users/settings")
      assert has_element?(lv, "#current_password_for_email")
      assert has_element?(lv, "#current_password_for_password")

      {:ok, lv, _html} = conn |> log_in_user(without_password) |> live(~p"/users/settings")
      refute has_element?(lv, "#current_password_for_email")
      refute has_element?(lv, "#current_password_for_password")
    end
  end

  describe "update email form" do
    setup %{conn: conn} do
      user = user_fixture()
      %{conn: log_in_user(conn, user), user: user}
    end

    test "sends the link that changes the address, to the new address, and tells the old one", %{
      conn: conn,
      user: user
    } do
      new_email = unique_user_email()

      {:ok, lv, _html} = live(conn, ~p"/users/settings")

      result =
        lv
        |> form("#email_form", %{
          "user" => %{"email" => new_email},
          "current_password" => valid_user_password()
        })
        |> render_submit()

      assert result =~ "A link to confirm your email"
      # The address changes only when the link is opened
      assert Accounts.get_user_by_email(user.email)
      refute Accounts.get_user_by_email(new_email)

      # The notice to the old address (Dwarpal's own wording: no letter of the site yet), then the link to the new one
      assert_email_sent(to: {"", user.email})
      assert_email_sent(to: {"", new_email})
    end

    test "sends the e-mail that confirms the new address in the language saved on the account",
         %{conn: conn, user: user} do
      {:ok, _user} = Accounts.update_user_profile(user, %{locale: "es-es"})
      new_email = unique_user_email()

      {:ok, lv, _html} = live(conn, ~p"/users/settings")

      lv
      |> form("#email_form", %{
        "user" => %{"email" => new_email},
        "current_password" => valid_user_password()
      })
      |> render_submit()

      assert_email_sent(to: {"", user.email})

      assert_email_sent(fn email ->
        email.to == [{"", new_email}] and
          email.subject == "Confirma tu nuevo correo electrónico de QuickSlips" and
          email.html_body =~ ~s(<html lang="es")
      end)
    end

    test "does not send anything when the current password is wrong", %{conn: conn, user: user} do
      {:ok, lv, _html} = live(conn, ~p"/users/settings")
      new_email = unique_user_email()

      result =
        lv
        |> form("#email_form", %{
          "user" => %{"email" => new_email},
          "current_password" => "not my password"
        })
        |> render_submit()

      assert result =~ "is not valid"
      refute result =~ "A link to confirm your email"
      refute_email_sent()
      assert Accounts.get_user_by_email(user.email)
    end

    test "renders errors with invalid data (phx-change)", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/users/settings")

      result =
        lv
        |> element("#email_form")
        |> render_change(%{"user" => %{"email" => "with spaces"}})

      assert result =~ "Change Email"
      assert result =~ "must have the @ sign and no spaces"
    end

    test "renders errors with invalid data (phx-submit)", %{conn: conn, user: user} do
      {:ok, lv, _html} = live(conn, ~p"/users/settings")

      result =
        lv
        |> form("#email_form", %{
          "user" => %{"email" => user.email},
          "current_password" => valid_user_password()
        })
        |> render_submit()

      assert result =~ "Change Email"
      assert result =~ "did not change"
    end
  end

  describe "update password form" do
    setup %{conn: conn} do
      user = user_fixture()
      %{conn: log_in_user(conn, user), user: user}
    end

    test "updates the user password, ends the other sessions and logs in again", %{
      conn: conn,
      user: user
    } do
      new_password = "A brand new pass 77"
      other_session = Accounts.generate_user_session_token(user)

      {:ok, lv, _html} = live(conn, ~p"/users/settings")

      form =
        form(lv, "#password_form", %{
          "current_password" => valid_user_password(),
          "user" => %{"password" => new_password, "password_confirmation" => new_password}
        })

      render_submit(form)

      new_password_conn = follow_trigger_action(form, conn)

      assert redirected_to(new_password_conn) == ~p"/users/settings"
      assert get_session(new_password_conn, :user_token) != get_session(conn, :user_token)
      assert Accounts.get_user_by_session_token(get_session(new_password_conn, :user_token))
      refute Accounts.get_user_by_session_token(other_session)

      assert Phoenix.Flash.get(new_password_conn.assigns.flash, :info) =~
               "Password updated successfully"

      assert {:ok, _user} = Accounts.authenticate(user.email, new_password, ip: "198.51.100.1")
    end

    test "does not change it when the current password is wrong", %{conn: conn, user: user} do
      {:ok, lv, _html} = live(conn, ~p"/users/settings")

      form =
        form(lv, "#password_form", %{
          "current_password" => "not my password",
          "user" => %{
            "password" => "A brand new pass 77",
            "password_confirmation" => "A brand new pass 77"
          }
        })

      render_submit(form)
      conn = follow_trigger_action(form, conn)

      assert redirected_to(conn) == ~p"/users/settings"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "Could not update the password"

      assert {:ok, _user} =
               Accounts.authenticate(user.email, valid_user_password(), ip: "198.51.100.2")
    end

    test "a person who has no password yet can set one without a current one", %{conn: conn} do
      user = unconfirmed_passwordless_user_fixture()
      conn = log_in_user(conn, user)

      {:ok, lv, _html} = live(conn, ~p"/users/settings")

      form =
        form(lv, "#password_form", %{
          "user" => %{
            "password" => "A brand new pass 77",
            "password_confirmation" => "A brand new pass 77"
          }
        })

      render_submit(form)
      conn = follow_trigger_action(form, conn)

      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Password updated successfully"
      assert Accounts.get_user!(user.id).hashed_password
    end

    test "renders errors with invalid data (phx-change)", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/users/settings")

      result =
        lv
        |> element("#password_form")
        |> render_change(%{
          "user" => %{"password" => "short", "password_confirmation" => "does not match"}
        })

      assert result =~ "Save Password"
      assert result =~ "should be at least 8 character(s)"
      assert result =~ "does not match password"
    end

    test "renders errors with invalid data (phx-submit)", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/users/settings")

      result =
        lv
        |> form("#password_form", %{
          "current_password" => valid_user_password(),
          "user" => %{"password" => "short", "password_confirmation" => "does not match"}
        })
        |> render_submit()

      assert result =~ "Save Password"
      assert result =~ "should be at least 8 character(s)"
      assert result =~ "does not match password"
    end
  end

  describe "confirm email" do
    setup %{conn: conn} do
      user = user_fixture()
      email = unique_user_email()
      token = change_email_token(user, email)

      %{conn: log_in_user(conn, user), token: token, email: email, user: user}
    end

    test "updates the user email once", %{conn: conn, user: user, token: token, email: email} do
      first = get(conn, ~p"/users/settings/confirm-email/#{token}")

      assert redirected_to(first) == ~p"/users/settings"
      assert Phoenix.Flash.get(first.assigns.flash, :info) == "Email changed successfully."
      refute Accounts.get_user_by_email(user.email)
      assert Accounts.get_user_by_email(email)

      # the other sessions are ended by a change of address, so the person logs in again to use the link a second time
      again =
        build_conn()
        |> log_in_user(Accounts.get_user_by_email(email))
        |> get(~p"/users/settings/confirm-email/#{token}")

      assert redirected_to(again) == ~p"/users/settings"

      assert Phoenix.Flash.get(again.assigns.flash, :error) ==
               "Email change link is invalid or it has expired."
    end

    test "does not update email with invalid token", %{conn: conn, user: user} do
      conn = get(conn, ~p"/users/settings/confirm-email/oops")

      assert redirected_to(conn) == ~p"/users/settings"

      assert Phoenix.Flash.get(conn.assigns.flash, :error) ==
               "Email change link is invalid or it has expired."

      assert Accounts.get_user_by_email(user.email)
    end

    test "redirects if user is not logged in", %{token: token} do
      conn = get(build_conn(), ~p"/users/settings/confirm-email/#{token}")

      assert redirected_to(conn) == ~p"/users/log-in"

      assert Phoenix.Flash.get(conn.assigns.flash, :error) ==
               "You must log in to access this page."
    end

    test "the link of somebody else's change does not change this person's address", %{
      token: token
    } do
      other = user_fixture()

      conn = build_conn() |> log_in_user(other) |> get(~p"/users/settings/confirm-email/#{token}")

      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "invalid or it has expired"
      assert Accounts.get_user!(other.id).email == other.email
    end
  end
end
