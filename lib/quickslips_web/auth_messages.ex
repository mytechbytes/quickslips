defmodule QuickSlipsWeb.AuthMessages do
  @moduledoc """
  What the log-in and sign-up pages say when one of their brakes holds a visitor back (`QuickSlips.AuthLimits`), in the
  language of the page. The same words are used by the pages (LiveViews) and by the log-in with a password (a controller).
  """
  use Gettext, backend: QuickSlipsWeb.Gettext

  @doc "The Turnstile check was not passed: none, a bad token, or Cloudflare could not be reached."
  def check_failed do
    gettext(
      "We couldn't check that you are a person. Reload the page and try again, or continue with Google."
    )
  end

  @doc "Too many e-mails were asked for (from this address, for this e-mail address, or from the whole site)."
  def too_many_mails, do: gettext("Too many e-mails were asked for. Please try again later.")

  @doc "Too many wrong passwords (from this address or for this e-mail address)."
  def too_many_logins,
    do: gettext("Too many log-in attempts. Please wait a few minutes and try again.")

  @doc "The password log-in of an account is paused after repeated wrong passwords; `minutes` is how long is left."
  def locked(minutes) do
    ngettext(
      "Too many wrong passwords. Password log-in for this account is paused for about %{count} more minute. You can log in with an email link now, or reset your password.",
      "Too many wrong passwords. Password log-in for this account is paused for about %{count} more minutes. You can log in with an email link now, or reset your password.",
      minutes
    )
  end

  @doc "The e-mail address of a signed-in account is not confirmed yet (shown after a log-in with a password)."
  def unconfirmed do
    gettext(
      "Your email address is not confirmed yet. Open the link we sent you, or ask for a new one in Settings."
    )
  end

  @doc """
  The words of a message that Dwarpal puts in the flash in English (it has no translations of its own for them), in the
  language of the page. Any other message is returned as it is. The flash shows its message through this.
  """
  def localize("You must log in to access this page."),
    do: gettext("You must log in to access this page.")

  def localize(message), do: message
end
