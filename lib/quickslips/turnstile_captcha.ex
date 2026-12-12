defmodule QuickSlips.TurnstileCaptcha do
  @moduledoc """
  The Turnstile check of the site as a `Dwarpal.Captcha` (`config :dwarpal, captcha: [module: QuickSlips.TurnstileCaptcha]`).

    * `verify/2` is `QuickSlips.Turnstile.verify/1`. The address is not given to Cloudflare, as in the log-in page
      today: the `:ip` of the context is the key that the caller gives Dwarpal for its brakes (`QuickSlips.ClientIp.key/1`,
      where an IPv6 address is cut to its /64), not an address to check.
    * `required?/1` asks for the check the way the log-in page does: for the sign-in only after a few wrong passwords
      from the same address (`QuickSlips.AuthLimits.captcha_required?/1`), and for the other actions always, as the site
      does for its sign-up and "e-mail me a link" forms. It looks at the address key only, never at the e-mail or at
      whether an account exists, so an address with an account and one without are treated alike.
  """
  @behaviour Dwarpal.Captcha

  alias QuickSlips.{AuthLimits, ClientIp, Turnstile}

  @impl true
  def verify(token, _context), do: Turnstile.verify(token)

  @impl true
  def required?(%{action: :sign_in, ip: ip}), do: AuthLimits.captcha_required?(ClientIp.key(ip))
  def required?(_context), do: true
end
