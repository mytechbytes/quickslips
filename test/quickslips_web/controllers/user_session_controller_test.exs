defmodule QuickSlipsWeb.UserSessionControllerTest do
  use QuickSlipsWeb.ConnCase, async: true

  import QuickSlips.AccountsFixtures
  import QuickSlips.RateLimitHelpers

  alias Dwarpal.Accounts

  setup %{conn: conn} do
    %{
      # Each test comes from an address of its own, so that the counters of one cannot reach another.
      conn: %{conn | remote_ip: unique_ip()},
      unconfirmed_user: unconfirmed_user_fixture(),
      user: user_fixture()
    }
  end

  describe "POST /users/log-in - email and password" do
    test "logs the user in, and lands on the settings page", %{conn: conn, user: user} do
      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{"email" => user.email, "password" => valid_user_password()}
        })

      assert get_session(conn, :user_token)
      assert redirected_to(conn) == ~p"/users/settings"
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Welcome back!"

      # Now do a logged in request and assert on the menu
      conn = get(conn, ~p"/en-in")
      response = html_response(conn, 200)
      assert response =~ ~p"/users/settings"
      assert response =~ ~p"/users/log-out"
    end

    test "logs the user in with remember me", %{conn: conn, user: user} do
      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{
            "email" => user.email,
            "password" => valid_user_password(),
            "remember_me" => "true"
          }
        })

      assert conn.resp_cookies["_quick_slips_web_user_remember_me"]
      assert redirected_to(conn) == ~p"/users/settings"
    end

    test "does not leave a remember-me cookie when it is not asked for", %{conn: conn, user: user} do
      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{"email" => user.email, "password" => valid_user_password()}
        })

      refute conn.resp_cookies["_quick_slips_web_user_remember_me"]
    end

    test "logs the user in with return to", %{conn: conn, user: user} do
      conn =
        conn
        |> init_test_session(user_return_to: "/foo/bar")
        |> post(~p"/users/log-in", %{
          "user" => %{"email" => user.email, "password" => valid_user_password()}
        })

      assert redirected_to(conn) == "/foo/bar"
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Welcome back!"
    end

    test "does not follow a return-to address on another site", %{conn: conn, user: user} do
      conn =
        conn
        |> init_test_session(user_return_to: "//evil.example.com/x")
        |> post(~p"/users/log-in", %{
          "user" => %{"email" => user.email, "password" => valid_user_password()}
        })

      assert redirected_to(conn) == ~p"/users/settings"
    end

    test "redirects to login page with invalid credentials", %{conn: conn, user: user} do
      conn =
        post(conn, ~p"/users/log-in?mode=password", %{
          "user" => %{"email" => user.email, "password" => "invalid_password"}
        })

      assert Phoenix.Flash.get(conn.assigns.flash, :error) == "Invalid email or password"
      assert redirected_to(conn) == ~p"/users/log-in"
      refute get_session(conn, :user_token)
    end

    test "says the same of an address that has no account", %{conn: conn} do
      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{"email" => unique_user_email(), "password" => "invalid_password"}
        })

      assert Phoenix.Flash.get(conn.assigns.flash, :error) == "Invalid email or password"
      assert redirected_to(conn) == ~p"/users/log-in"
    end

    test "does not take a form that has no password", %{conn: conn, user: user} do
      conn = post(conn, ~p"/users/log-in", %{"user" => %{"email" => user.email}})

      assert Phoenix.Flash.get(conn.assigns.flash, :error) == "Invalid email or password"
      assert redirected_to(conn) == ~p"/users/log-in"
    end

    test "an account that has no password cannot be entered with one", %{conn: conn} do
      user = unconfirmed_passwordless_user_fixture()

      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{"email" => user.email, "password" => valid_user_password()}
        })

      refute get_session(conn, :user_token)
      assert Phoenix.Flash.get(conn.assigns.flash, :error) == "Invalid email or password"
    end
  end

  describe "POST /users/log-in - an account that is paused after wrong passwords" do
    test "is told so, with the time that is left, even for the right password", %{
      conn: conn,
      user: user
    } do
      lock_user(user, 10)

      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{"email" => user.email, "password" => valid_user_password()}
        })

      refute get_session(conn, :user_token)
      assert redirected_to(conn) == ~p"/users/log-in"
      error = Phoenix.Flash.get(conn.assigns.flash, :error)
      assert error =~ "Password log-in for this account is paused for about"
      assert error =~ "10 more minutes"
      assert error =~ "email link"
      # The address is kept on the page
      assert Phoenix.Flash.get(conn.assigns.flash, :email) == user.email
    end

    test "counts the minutes that are left, and never says less than one", %{
      conn: conn,
      user: user
    } do
      lock_user(user, 1)

      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{"email" => user.email, "password" => "wrong password"}
        })

      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "about 1 more minute."
    end

    test "is reached by wrong passwords: after the last allowed one, the next is told", %{
      conn: conn,
      user: user
    } do
      max = Dwarpal.Config.get([:lockout, :max_attempts])

      for _ <- 1..max do
        post(conn, ~p"/users/log-in", %{
          "user" => %{"email" => user.email, "password" => "wrong password"}
        })
      end

      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{"email" => user.email, "password" => valid_user_password()}
        })

      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "paused"
      refute get_session(conn, :user_token)
    end

    test "does not stop the log-in with an email link", %{conn: conn, user: user} do
      lock_user(user)
      {token, _hashed_token} = generate_user_magic_link_token(user)

      conn = post(conn, ~p"/users/log-in", %{"user" => %{"token" => token}})

      assert get_session(conn, :user_token)
    end

    test "is not said of an address with no account, or of a wrong password on an account that is not paused",
         %{
           conn: conn,
           user: user
         } do
      for email <- [unique_user_email(), user.email] do
        conn =
          post(conn, ~p"/users/log-in", %{
            "user" => %{"email" => email, "password" => "wrong password"}
          })

        assert Phoenix.Flash.get(conn.assigns.flash, :error) == "Invalid email or password"
      end
    end

    test "is lifted when the time is over", %{conn: conn, user: user} do
      lock_user(user, -1)

      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{"email" => user.email, "password" => valid_user_password()}
        })

      assert get_session(conn, :user_token)
    end
  end

  describe "POST /users/log-in - an account whose address is not confirmed" do
    test "is let in with the password, and told on the next page how to confirm", %{
      conn: conn,
      unconfirmed_user: user
    } do
      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{"email" => user.email, "password" => valid_user_password()}
        })

      assert get_session(conn, :user_token)
      assert redirected_to(conn) == ~p"/users/settings"
      info = Phoenix.Flash.get(conn.assigns.flash, :info)
      assert info =~ "Welcome back!"
      assert info =~ "Your email address is not confirmed yet"
    end

    test "a confirmed account is not told", %{conn: conn, user: user} do
      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{"email" => user.email, "password" => valid_user_password()}
        })

      refute Phoenix.Flash.get(conn.assigns.flash, :info) =~ "not confirmed"
    end
  end

  describe "POST /users/log-in - a password that an earlier version of the site made" do
    # The accounts that came across in the cutover have a bcrypt hash; the first good log-in replaces it with Argon2.
    test "is accepted, and is replaced by an Argon2 hash", %{conn: conn, user: user} do
      use_bcrypt_password(user)

      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{"email" => user.email, "password" => valid_user_password()}
        })

      assert get_session(conn, :user_token)
      assert redirected_to(conn) == ~p"/users/settings"
      assert "$argon2" <> _ = Accounts.get_user!(user.id).hashed_password
    end

    test "is refused when it is wrong, and the hash stays as it was", %{conn: conn, user: user} do
      old_hash = use_bcrypt_password(user)

      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{"email" => user.email, "password" => "Not the password 1"}
        })

      refute get_session(conn, :user_token)
      assert Accounts.get_user!(user.id).hashed_password == old_hash
    end
  end

  describe "POST /users/log-in - magic link" do
    test "logs the user in", %{conn: conn, user: user} do
      {token, _hashed_token} = generate_user_magic_link_token(user)

      conn = post(conn, ~p"/users/log-in", %{"user" => %{"token" => token}})

      assert get_session(conn, :user_token)
      assert redirected_to(conn) == ~p"/users/settings"

      # Now do a logged in request and assert on the menu
      conn = get(conn, ~p"/en-in")
      response = html_response(conn, 200)
      assert response =~ ~p"/users/settings"
      assert response =~ ~p"/users/log-out"
    end

    test "works once", %{conn: conn, user: user} do
      {token, _hashed_token} = generate_user_magic_link_token(user)

      first = post(conn, ~p"/users/log-in", %{"user" => %{"token" => token}})
      assert get_session(first, :user_token)

      second = post(build_conn(), ~p"/users/log-in", %{"user" => %{"token" => token}})
      refute get_session(second, :user_token)
      assert redirected_to(second) == ~p"/users/log-in"
    end

    test "confirms an account that was not confirmed: the link came to the address", %{
      conn: conn,
      unconfirmed_user: user
    } do
      {token, _hashed_token} = generate_user_magic_link_token(user)
      refute user.confirmed_at

      conn = post(conn, ~p"/users/log-in", %{"user" => %{"token" => token}})

      assert get_session(conn, :user_token)
      assert redirected_to(conn) == ~p"/users/settings"
      assert Accounts.get_user!(user.id).confirmed_at
    end

    test "redirects to login page when magic link is invalid", %{conn: conn} do
      conn = post(conn, ~p"/users/log-in", %{"user" => %{"token" => "invalid"}})

      assert Phoenix.Flash.get(conn.assigns.flash, :error) ==
               "The link is invalid or it has expired."

      assert redirected_to(conn) == ~p"/users/log-in"
    end
  end

  describe "DELETE /users/log-out" do
    test "logs the user out", %{conn: conn, user: user} do
      conn = conn |> log_in_user(user) |> delete(~p"/users/log-out")
      assert redirected_to(conn) == ~p"/"
      refute get_session(conn, :user_token)
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Logged out successfully"
    end

    test "ends the session on the server, so the old cookie is of no use", %{
      conn: conn,
      user: user
    } do
      logged_in = log_in_user(conn, user)
      token = get_session(logged_in, :user_token)
      assert Accounts.get_user_by_session_token(token)

      delete(logged_in, ~p"/users/log-out")

      refute Accounts.get_user_by_session_token(token)
    end

    test "can end the sessions of every device", %{conn: conn, user: user} do
      one = log_in_user(conn, user)
      other_token = Accounts.generate_user_session_token(user)

      delete(one, ~p"/users/log-out?all=true")

      refute Accounts.get_user_by_session_token(other_token)
    end

    test "succeeds even if the user is not logged in", %{conn: conn} do
      conn = delete(conn, ~p"/users/log-out")
      assert redirected_to(conn) == ~p"/"
      refute get_session(conn, :user_token)
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Logged out successfully"
    end
  end

  describe "the session a log-in makes" do
    test "is a new one: what was in the session before is gone", %{conn: conn, user: user} do
      conn =
        conn
        |> init_test_session(planted: "from before the log-in")
        |> post(~p"/users/log-in", %{
          "user" => %{"email" => user.email, "password" => valid_user_password()}
        })

      refute get_session(conn, :planted)
    end
  end
end
