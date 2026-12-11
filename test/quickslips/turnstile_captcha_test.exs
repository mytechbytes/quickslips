defmodule QuickSlips.TurnstileCaptchaTest do
  # Not async: the rules of the rate limiter belong to the whole application.
  use ExUnit.Case, async: false

  import QuickSlips.RateLimitHelpers

  alias QuickSlips.{AuthLimits, ClientIp, TurnstileCaptcha}

  defp context(action, ip, extra \\ []),
    do:
      Map.merge(
        %{action: action, ip: ip, email: "someone@example.com", user: nil},
        Map.new(extra)
      )

  describe "required?/1 for the sign-in" do
    test "is not asked of somebody who has not failed, and is asked after a few wrong passwords from the address" do
      put_limit(:login_captcha, 2, 900)
      ip = unique_key()

      refute TurnstileCaptcha.required?(context(:sign_in, ip))

      AuthLimits.record_login_failure(ip, "a@example.com")
      refute TurnstileCaptcha.required?(context(:sign_in, ip))

      AuthLimits.record_login_failure(ip, "b@example.com")
      assert TurnstileCaptcha.required?(context(:sign_in, ip))

      # Another address is not touched.
      refute TurnstileCaptcha.required?(context(:sign_in, unique_key()))
    end

    test "is the same for an address with an account and one without, and for any e-mail typed" do
      put_limit(:login_captcha, 1, 900)
      ip = unique_key()
      AuthLimits.record_login_failure(ip, "x@example.com")

      known =
        context(:sign_in, ip,
          user: %{id: 1, email: "known@example.com"},
          email: "known@example.com"
        )

      unknown = context(:sign_in, ip, user: nil, email: "nobody@example.com")

      assert TurnstileCaptcha.required?(known)
      assert TurnstileCaptcha.required?(unknown)

      quiet = unique_key()
      refute TurnstileCaptcha.required?(context(:sign_in, quiet, user: %{id: 1}))
      refute TurnstileCaptcha.required?(context(:sign_in, quiet, user: nil))
    end

    test "counts an address by its key: the same IPv6 /64 is one visitor" do
      put_limit(:login_captcha, 1, 900)
      key = ClientIp.key({0x2001, 0xDB8, 1, 2, 3, 4, 5, 6})
      AuthLimits.record_login_failure(key, "x@example.com")

      assert TurnstileCaptcha.required?(context(:sign_in, key))

      assert TurnstileCaptcha.required?(
               context(:sign_in, ClientIp.key({0x2001, 0xDB8, 1, 2, 9, 9, 9, 9}))
             )
    end
  end

  test "required?/1 is always true for the other actions" do
    for action <- [:registration, :login_link, :password_reset] do
      assert TurnstileCaptcha.required?(context(action, unique_key()))
    end
  end

  describe "verify/2" do
    test "passes when Cloudflare says a person is there" do
      Req.Test.stub(QuickSlips.Turnstile, fn conn -> Req.Test.json(conn, %{"success" => true}) end)

      assert :ok = TurnstileCaptcha.verify("a-token", context(:registration, "203.0.113.9"))
    end

    test "fails when Cloudflare says no, and when there is no token" do
      Req.Test.stub(QuickSlips.Turnstile, fn conn ->
        Req.Test.json(conn, %{"success" => false})
      end)

      assert {:error, :turnstile_failed} =
               TurnstileCaptcha.verify("a-token", context(:sign_in, "x"))

      assert {:error, :turnstile_failed} = TurnstileCaptcha.verify(nil, context(:sign_in, "x"))
      assert {:error, :turnstile_failed} = TurnstileCaptcha.verify("", context(:sign_in, "x"))
    end

    test "does not hand the address key to Cloudflare as an address to check" do
      test = self()

      Req.Test.stub(QuickSlips.Turnstile, fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        send(test, {:asked, body})
        Req.Test.json(conn, %{"success" => true})
      end)

      assert :ok = TurnstileCaptcha.verify("a-token", context(:sign_in, "2001:db8:1:2::/64"))
      assert_received {:asked, body}
      refute body =~ "remoteip"
    end
  end

  test "Dwarpal asks the module before the work: no token fails, a good one passes" do
    ip = unique_key()
    Req.Test.stub(QuickSlips.Turnstile, fn conn -> Req.Test.json(conn, %{"success" => true}) end)

    assert {:error, :captcha} =
             Dwarpal.Captcha.check(:registration, nil, %{ip: ip, email: "a@example.com"})

    assert :ok =
             Dwarpal.Captcha.check(:registration, "a-token", %{ip: ip, email: "a@example.com"})

    # A sign-in is not checked until the address has failed.
    assert :ok = Dwarpal.Captcha.check(:sign_in, nil, %{ip: ip, email: "a@example.com"})
  end
end
