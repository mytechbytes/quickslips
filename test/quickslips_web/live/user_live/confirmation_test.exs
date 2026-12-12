defmodule QuickSlipsWeb.UserLive.ConfirmationTest do
  # The two pages that an e-mail link opens: the link that logs in (`/users/log-in/:token`, `MagicLink`) and the link
  # that confirms an account (`/users/confirm/:token`, `Confirmation`).
  use QuickSlipsWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import QuickSlips.AccountsFixtures

  alias Dwarpal.Accounts

  setup do
    %{unconfirmed_user: unconfirmed_user_fixture(), confirmed_user: user_fixture()}
  end

  defp login_token(user),
    do: extract_user_token(fn url -> Accounts.deliver_login_instructions(user, url) end)

  defp confirm_token(user),
    do:
      extract_user_token(fn url -> Accounts.deliver_user_confirmation_instructions(user, url) end)

  describe "the link that logs in" do
    test "shows who is about to log in, and asks for a click", %{conn: conn, confirmed_user: user} do
      {:ok, lv, html} = live(conn, ~p"/users/log-in/#{login_token(user)}")

      assert html =~ user.email
      assert html =~ "Keep me logged in on this device"
      assert has_element?(lv, "#login_form")
    end

    test "logs in, and the link is used up", %{conn: conn, confirmed_user: user} do
      token = login_token(user)
      {:ok, lv, _html} = live(conn, ~p"/users/log-in/#{token}")

      form = form(lv, "#login_form", %{"user" => %{"token" => token}})
      render_submit(form)

      conn = follow_trigger_action(form, conn)

      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Welcome back!"
      assert get_session(conn, :user_token)
      assert redirected_to(conn) == ~p"/users/settings"
      assert Accounts.get_user!(user.id).confirmed_at == user.confirmed_at

      # log out, new conn
      conn = build_conn()

      {:ok, _lv, html} =
        live(conn, ~p"/users/log-in/#{token}")
        |> follow_redirect(conn, ~p"/users/log-in")

      assert html =~ "Magic link is invalid or it has expired"
    end

    test "confirms an account that was not confirmed: the link came to the address", %{
      conn: conn,
      unconfirmed_user: user
    } do
      token = login_token(user)
      {:ok, lv, _html} = live(conn, ~p"/users/log-in/#{token}")

      form = form(lv, "#login_form", %{"user" => %{"token" => token}})
      render_submit(form)
      conn = follow_trigger_action(form, conn)

      assert get_session(conn, :user_token)
      assert Accounts.get_user!(user.id).confirmed_at
    end

    test "is a page for a visitor who is not logged in: a logged-in one is sent to the settings",
         %{
           conn: conn,
           confirmed_user: user
         } do
      token = login_token(user)

      assert {:error, {:redirect, %{to: "/users/settings"}}} =
               conn |> log_in_user(user) |> live(~p"/users/log-in/#{token}")
    end

    test "sends an invalid token back to the log-in page", %{conn: conn} do
      {:ok, _lv, html} =
        live(conn, ~p"/users/log-in/invalid-token")
        |> follow_redirect(conn, ~p"/users/log-in")

      assert html =~ "Magic link is invalid or it has expired"
    end
  end

  describe "the link that confirms an account" do
    test "asks for a click, so a mail scanner that opens the link does not use it up", %{
      conn: conn,
      unconfirmed_user: user
    } do
      token = confirm_token(user)

      {:ok, lv, html} = live(conn, ~p"/users/confirm/#{token}")

      assert html =~ "Confirm my account"
      assert has_element?(lv, "#confirm_button")
      refute Accounts.get_user!(user.id).confirmed_at
    end

    test "confirms the account, then sends the person to log in", %{
      conn: conn,
      unconfirmed_user: user
    } do
      token = confirm_token(user)
      {:ok, lv, _html} = live(conn, ~p"/users/confirm/#{token}")

      {:ok, _lv, html} =
        lv
        |> element("#confirm_button")
        |> render_click()
        |> follow_redirect(conn, ~p"/users/log-in")

      assert html =~ "Your account was confirmed."
      assert Accounts.get_user!(user.id).confirmed_at
    end

    test "works once", %{conn: conn, unconfirmed_user: user} do
      token = confirm_token(user)
      {:ok, first, _html} = live(conn, ~p"/users/confirm/#{token}")
      {:ok, second, _html} = live(conn, ~p"/users/confirm/#{token}")

      first |> element("#confirm_button") |> render_click()

      {:ok, conn} =
        second |> element("#confirm_button") |> render_click() |> follow_redirect(conn, ~p"/")

      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "invalid or it has expired"
    end

    test "says so when the link is not a good one", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/users/confirm/not-a-token")

      {:ok, conn} =
        lv |> element("#confirm_button") |> render_click() |> follow_redirect(conn, ~p"/")

      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "invalid or it has expired"
    end

    test "can be opened by somebody who is logged in", %{conn: conn, unconfirmed_user: user} do
      token = confirm_token(user)
      other = user_fixture()

      {:ok, lv, _html} = conn |> log_in_user(other) |> live(~p"/users/confirm/#{token}")

      lv |> element("#confirm_button") |> render_click()

      assert Accounts.get_user!(user.id).confirmed_at
    end
  end
end
