defmodule QuickSlips.Confirmations do
  @moduledoc """
  Asking for the confirmation e-mail again, from the "resend" page (`/users/confirm`), for an address that has not
  confirmed.

  Dwarpal sends the confirmation e-mail when somebody signs up, but has no request with brakes for sending it again, so
  this is the same recipe as `Dwarpal.Accounts.request_login_link/3`: the count per address and per e-mail
  (`Dwarpal.RateLimit`, the `:magic_link` rule, which is also the one of the link and sign-up forms), then the check
  (Turnstile, through `QuickSlips.TurnstileCaptcha`; the link forms share one action, `:login_link`), and only then the
  e-mail, sent in the background so that the answer takes as long for an address that is not there, or already
  confirmed, as for one that is.

  The answer is `:ok` whatever the address is. The page never says whether an address has an account, or whether it is
  confirmed.
  """
  require Logger

  alias Dwarpal.Accounts

  @type result :: :ok | {:error, {:rate_limited, pos_integer()} | :captcha}

  @doc """
  Sends the confirmation e-mail to `email` if it has an account that is not confirmed. Options: `:ip` (the counter key
  of the visitor, `QuickSlips.ClientIp.key/1`) and `:captcha` (the token of the check).
  """
  @spec request(String.t(), (String.t() -> String.t()), keyword()) :: result()
  def request(email, url_fun, opts \\ []) when is_binary(email) and is_function(url_fun, 1) do
    user = Accounts.get_user_by_email(email)

    with :ok <- Dwarpal.RateLimit.check(:magic_link, ip: opts[:ip], email: email),
         :ok <-
           Dwarpal.Captcha.check(:login_link, opts[:captcha], %{
             ip: opts[:ip],
             email: email,
             user: user
           }) do
      if user && not Accounts.confirmed?(user), do: deliver(fn -> send_link(user, url_fun) end)
      :ok
    end
  end

  defp send_link(user, url_fun) do
    case Accounts.deliver_user_confirmation_instructions(user, url_fun) do
      {:error, :already_confirmed} -> :ok
      other -> other
    end
  end

  # In the background, like Dwarpal's own e-mails, unless its configuration says otherwise.
  defp deliver(fun) do
    if Dwarpal.Config.get([:email, :async]) do
      Task.Supervisor.start_child(Dwarpal.TaskSupervisor, fn ->
        try do
          fun.()
        rescue
          error -> Logger.error("confirmation e-mail: " <> Exception.message(error))
        end
      end)

      :ok
    else
      fun.()
      :ok
    end
  end
end
