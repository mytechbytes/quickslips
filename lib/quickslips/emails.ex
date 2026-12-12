defmodule QuickSlips.Emails do
  @moduledoc """
  The wording of the e-mails Dwarpal sends (`config :dwarpal, email: [templates: QuickSlips.Emails]`), made from the
  letters of `QuickSlips.Emails.Letters` and printed by `QuickSlips.Mail.render/2`, so the look is the one of every other
  e-mail of the site.

  The language is the one of the recipient's saved locale (`assigns.locale`, in any case: Dwarpal may give `"hi-IN"`,
  the site's codes are `"hi-in"`), and the default locale when it is missing or not one of `QuickSlips.Locales`.
  Every kind Dwarpal sends has a letter here except the invitation to a workspace (QuickSlips has none), which falls back to
  `Dwarpal.Email.Default`.
  """
  @behaviour Dwarpal.Email.Templates

  alias QuickSlips.Emails.Letters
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

  defp letter(:confirmation, a, locale), do: Letters.confirmation(a.email, a.url, locale)
  defp letter(:magic_link, a, locale), do: Letters.login(a.email, a.url, locale)

  defp letter(:change_email_instructions, a, locale),
    do: Letters.update_email(a.email, a.url, locale)

  defp letter(:reset_password, a, locale), do: Letters.reset_password(a.email, a.url, locale)

  defp letter(:lockout, a, locale), do: Letters.lockout(a.email, a.minutes, locale)

  defp letter(:change_email_notice, a, locale),
    do: Letters.change_email_notice(a.email, a.new_email, locale)

  defp letter(_kind, _assigns, _locale), do: nil
end
