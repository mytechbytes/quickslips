defmodule QuickSlipsWeb.UserLive.SessionsTest do
  use QuickSlipsWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import QuickSlips.AccountsFixtures

  alias Dwarpal.Accounts
  alias Dwarpal.Accounts.UserToken
  alias QuickSlips.Repo

  @chrome_mac "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36"
  @firefox_linux "Mozilla/5.0 (X11; Linux x86_64; rv:121.0) Gecko/20100101 Firefox/121.0"

  # A session of `user` that was made by a log-in from a browser (the user agent is what Dwarpal keeps of it).
  defp session_from(user, user_agent) do
    raw = Accounts.generate_user_session_token(user, user_agent: user_agent)
    token = Repo.get_by!(UserToken, token: UserToken.hash(raw), context: "session")
    {raw, token}
  end

  describe "the page" do
    test "redirects a visitor who is not logged in", %{conn: conn} do
      assert {:error, {:redirect, %{to: "/users/log-in", flash: flash}}} =
               live(conn, ~p"/users/sessions")

      assert %{"error" => "You must log in to access this page."} = flash
    end

    test "is linked from the settings page", %{conn: conn} do
      {:ok, lv, _html} = conn |> log_in_user(user_fixture()) |> live(~p"/users/settings")

      assert has_element?(lv, ~s(#devices-link[href="/users/sessions"]))
    end

    test "shows this device, marked, and says there is no other", %{conn: conn} do
      user = user_fixture()
      {:ok, lv, html} = conn |> log_in_user(user) |> live(~p"/users/sessions")

      assert html =~ "Your devices"
      assert has_element?(lv, "#sessions li", "This device")
      assert has_element?(lv, "#no-other-sessions")
      refute has_element?(lv, "#revoke_others")
      refute has_element?(lv, "#sessions button")
    end

    test "lists the sessions with the browser and system, this one marked, and a button for each of the others",
         %{conn: conn} do
      user = user_fixture()
      {_raw, chrome} = session_from(user, @chrome_mac)
      {_raw, firefox} = session_from(user, @firefox_linux)

      {:ok, lv, _html} = conn |> log_in_user(user) |> live(~p"/users/sessions")

      assert has_element?(lv, "#session_#{chrome.id}", "Chrome on macOS")
      assert has_element?(lv, "#session_#{firefox.id}", "Firefox on Linux")
      assert has_element?(lv, "#revoke_#{chrome.id}")
      assert has_element?(lv, "#revoke_#{firefox.id}")
      assert has_element?(lv, "#revoke_others")

      # One row says "This device", and it has no button
      assert lv
             |> render()
             |> LazyHTML.from_fragment()
             |> LazyHTML.query("#sessions li")
             |> Enum.count() == 3

      assert render(lv) =~ "This device"
    end

    test "says Unknown device for a browser that is not recognised", %{conn: conn} do
      user = user_fixture()
      {_raw, token} = session_from(user, "curl/8.0")

      {:ok, lv, _html} = conn |> log_in_user(user) |> live(~p"/users/sessions")

      assert has_element?(lv, "#session_#{token.id}", "Unknown device")
    end

    test "does not show the sessions of somebody else", %{conn: conn} do
      user = user_fixture()
      {_raw, others} = session_from(user_fixture(), @chrome_mac)

      {:ok, lv, _html} = conn |> log_in_user(user) |> live(~p"/users/sessions")

      refute has_element?(lv, "#session_#{others.id}")
    end

    test "does not show the address of a device", %{conn: conn} do
      user = user_fixture()
      raw = Accounts.generate_user_session_token(user, ip: "203.0.113.77")

      {:ok, _lv, html} = conn |> log_in_user(user) |> live(~p"/users/sessions")

      refute html =~ "203.0.113.77"
      assert Accounts.get_user_by_session_token(raw)
    end
  end

  describe "logging out of one device" do
    test "ends that session and leaves the others", %{conn: conn} do
      user = user_fixture()
      {raw, token} = session_from(user, @chrome_mac)
      {other_raw, _other} = session_from(user, @firefox_linux)
      conn = log_in_user(conn, user)
      {:ok, lv, _html} = live(conn, ~p"/users/sessions")

      html = lv |> element("#revoke_#{token.id}") |> render_click()

      assert html =~ "Logged out of that device."
      refute has_element?(lv, "#session_#{token.id}")
      refute Accounts.get_user_by_session_token(raw)
      assert Accounts.get_user_by_session_token(other_raw)
      assert Accounts.get_user_by_session_token(get_session(conn, :user_token))
    end

    test "says so when the session was already gone", %{conn: conn} do
      user = user_fixture()
      {raw, token} = session_from(user, @chrome_mac)
      {:ok, lv, _html} = conn |> log_in_user(user) |> live(~p"/users/sessions")

      Accounts.delete_user_session_token(raw)
      html = lv |> element("#revoke_#{token.id}") |> render_click()

      assert html =~ "That device was already logged out."
    end

    test "cannot end the session of somebody else", %{conn: conn} do
      user = user_fixture()
      {raw, token} = session_from(user_fixture(), @chrome_mac)
      {:ok, lv, _html} = conn |> log_in_user(user) |> live(~p"/users/sessions")

      html = render_click(lv, "revoke", %{"id" => token.id})

      assert html =~ "That device was already logged out."
      assert Accounts.get_user_by_session_token(raw)
    end
  end

  describe "logging out of all the other devices" do
    test "ends every session but this one", %{conn: conn} do
      user = user_fixture()
      {raw_one, _} = session_from(user, @chrome_mac)
      {raw_two, _} = session_from(user, @firefox_linux)
      conn = log_in_user(conn, user)
      {:ok, lv, _html} = live(conn, ~p"/users/sessions")

      html = lv |> element("#revoke_others") |> render_click()

      assert html =~ "Logged out of all other devices."
      refute Accounts.get_user_by_session_token(raw_one)
      refute Accounts.get_user_by_session_token(raw_two)
      assert Accounts.get_user_by_session_token(get_session(conn, :user_token))
      assert has_element?(lv, "#no-other-sessions")
      refute has_element?(lv, "#revoke_others")
    end

    test "leaves the sessions of other accounts alone", %{conn: conn} do
      user = user_fixture()
      {other_raw, _} = session_from(user_fixture(), @chrome_mac)
      session_from(user, @firefox_linux)
      {:ok, lv, _html} = conn |> log_in_user(user) |> live(~p"/users/sessions")

      lv |> element("#revoke_others") |> render_click()

      assert Accounts.get_user_by_session_token(other_raw)
    end
  end
end
