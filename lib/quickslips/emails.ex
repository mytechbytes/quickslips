defmodule QuickSlips.Emails do
  @moduledoc """
  The wording of the e-mails Dwarpal sends (`config :dwarpal, email: [templates: QuickSlips.Emails]`), made from the
  letters the site already has (`QuickSlips.Accounts.UserNotifier`) and printed by `QuickSlips.Mail.render/2`, so the
  look is the one of every other e-mail of the site.

  The language is the one of the recipient's saved locale (`assigns.locale`, in any case: Dwarpal may give `"hi-IN"`,
  the site's codes are `"hi-in"`), and the default locale when it is missing or not one of `QuickSlips.Locales`.
  A kind the site has no letter for yet (reset, lockout, invitations) falls back to `Dwarpal.Email.Default`.
  """
  @behaviour Dwarpal.Email.Templates

  alias QuickSlips.Accounts.{User, UserNotifier}
  alias QuickSlips.{Locales, Mail, Site}

  @impl true
  def render(kind, assigns) do
    case letter(kind, assigns, locale(assigns[:locale])) do
      nil ->
        Dwarpal.Email.Default.render(kind, assigns)

      letter ->
        %{html: html, text: text} =
          Mail.render(letter, invite_reply?: Site.contact_email() != nil)

        {letter.subject, text, html}
    end
  end

  defp locale(code) when is_binary(code) do
    case Locales.fetch(String.downcase(code)) do
      {:ok, locale} -> locale
      :error -> Locales.default()
    end
  end

  defp locale(_none), do: Locales.default()

  # The letters of the site take a user for the address of their foot line ("because <address> ...").
  defp user(assigns), do: %User{email: assigns[:email] || "", hashed_password: nil}

  defp letter(:confirmation, a, locale),
    do: UserNotifier.confirmation_letter(user(a), a.url, locale)

  defp letter(:magic_link, a, locale), do: UserNotifier.login_letter(user(a), a.url, locale)

  defp letter(:change_email_instructions, a, locale),
    do: UserNotifier.update_email_letter(user(a), a.url, locale)

  defp letter(_kind, _assigns, _locale), do: nil
end
