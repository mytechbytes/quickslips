defmodule QuickSlipsWeb.UserLive.ResetPasswordTest do
  use QuickSlipsWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import QuickSlips.AccountsFixtures

  alias Dwarpal.Accounts
  alias Dwarpal.Accounts.UserToken

  @new_password "A brand new pass 77"

  setup do
    user = user_fixture()

    token =
      extract_user_token(fn url ->
        Accounts.deliver_user_reset_password_instructions(user, url)
      end)

    %{user: user, token: token}
  end

  defp submit(lv, password, confirmation \\ nil) do
    lv
    |> form("#reset_password_form",
      user: %{password: password, password_confirmation: confirmation || password}
    )
    |> render_submit()
  end

  describe "a good link" do
    test "shows whose password it is and asks for the new one twice", %{
      conn: conn,
      user: user,
      token: token
    } do
      {:ok, lv, html} = live(conn, ~p"/users/reset-password/#{token}")

      assert html =~ "Choose a new password"
      assert html =~ user.email
      assert has_element?(lv, "#reset_password_form input[type=password][name='user[password]']")

      assert has_element?(
               lv,
               "#reset_password_form input[type=password][name='user[password_confirmation]']"
             )
    end

    test "sets the password, and the person logs in with it", %{
      conn: conn,
      user: user,
      token: token
    } do
      {:ok, lv, _html} = live(conn, ~p"/users/reset-password/#{token}")

      {:ok, _lv, html} =
        submit(lv, @new_password) |> follow_redirect(conn, ~p"/users/log-in")

      assert html =~ "Your password was changed"

      assert {:ok, _} = Accounts.authenticate(user.email, @new_password, ip: "198.51.100.1")

      assert {:error, :invalid_credentials} =
               Accounts.authenticate(user.email, valid_user_password(), ip: "198.51.100.1")

      logged_in =
        post(build_conn(), ~p"/users/log-in", %{
          "user" => %{"email" => user.email, "password" => @new_password}
        })

      assert get_session(logged_in, :user_token)
    end

    test "works once", %{conn: conn, token: token} do
      {:ok, lv, _html} = live(conn, ~p"/users/reset-password/#{token}")
      {:ok, _lv, _html} = submit(lv, @new_password) |> follow_redirect(conn, ~p"/users/log-in")

      {:ok, _lv, html} =
        live(build_conn(), ~p"/users/reset-password/#{token}")
        |> follow_redirect(build_conn(), ~p"/users/reset-password")

      assert html =~ "The reset link is invalid or it has expired"
    end

    test "ends every session of the account", %{conn: conn, user: user, token: token} do
      other_session = Accounts.generate_user_session_token(user)
      {:ok, lv, _html} = live(conn, ~p"/users/reset-password/#{token}")

      {:ok, _lv, _html} = submit(lv, @new_password) |> follow_redirect(conn, ~p"/users/log-in")

      refute Accounts.get_user_by_session_token(other_session)
    end

    test "lifts the pause after wrong passwords", %{conn: conn, user: user, token: token} do
      lock_user(user)

      assert Accounts.locked?(Accounts.get_user!(user.id))

      {:ok, lv, _html} = live(conn, ~p"/users/reset-password/#{token}")
      {:ok, _lv, _html} = submit(lv, @new_password) |> follow_redirect(conn, ~p"/users/log-in")

      refute Accounts.locked?(Accounts.get_user!(user.id))
    end

    test "tells what is wrong with the password as it is typed", %{conn: conn, token: token} do
      {:ok, lv, _html} = live(conn, ~p"/users/reset-password/#{token}")

      result =
        lv
        |> element("#reset_password_form")
        |> render_change(user: %{password: "short", password_confirmation: "does not match"})

      assert result =~ "should be at least 8 character(s)"
      assert result =~ "does not match password"
    end

    test "keeps the person on the page when the password is not good, and the link still works",
         %{conn: conn, user: user, token: token} do
      {:ok, lv, _html} = live(conn, ~p"/users/reset-password/#{token}")

      html = submit(lv, "short")

      assert html =~ "should be at least 8 character(s)"
      assert has_element?(lv, "#reset_password_form")

      assert {:ok, _} =
               Accounts.authenticate(user.email, valid_user_password(), ip: "198.51.100.3")

      assert {:ok, _lv, _html} = live(build_conn(), ~p"/users/reset-password/#{token}")
    end

    test "can be opened by a person who is signed in", %{conn: conn, user: user, token: token} do
      assert {:ok, _lv, _html} =
               conn |> log_in_user(user) |> live(~p"/users/reset-password/#{token}")
    end
  end

  describe "a link that is not good" do
    test "that is wrong sends the person to ask for a new one", %{conn: conn} do
      {:ok, _lv, html} =
        live(conn, ~p"/users/reset-password/not-a-token")
        |> follow_redirect(conn, ~p"/users/reset-password")

      assert html =~ "The reset link is invalid or it has expired"
      assert html =~ "Forgot your password?"
    end

    test "that has expired is told the same", %{conn: conn, token: token} do
      {:ok, decoded} = Base.url_decode64(token, padding: false)
      hashed = UserToken.hash(decoded)
      offset_user_token(hashed, -2, :day)

      {:ok, _lv, html} =
        live(conn, ~p"/users/reset-password/#{token}")
        |> follow_redirect(conn, ~p"/users/reset-password")

      assert html =~ "The reset link is invalid or it has expired"
    end

    test "that is the link of another kind (a log-in link) is told the same", %{
      conn: conn,
      user: user
    } do
      {login_token, _hashed} = generate_user_magic_link_token(user)

      assert {:error, {:live_redirect, %{to: "/users/reset-password"}}} =
               live(conn, ~p"/users/reset-password/#{login_token}")
    end
  end
end
