defmodule QuickSlips.Emails.Letters do
  @moduledoc """
  The e-mails about an account: confirming it, logging in with a link, and changing its address.

  Each one is described as a `QuickSlips.Mail.Letter` in the language the person chose on the site, and printed and sent
  by `QuickSlips.Mail`, which gives all the e-mails of the site the same look, the same sender and the same headers.
  Dwarpal builds and sends the e-mails (`QuickSlips.Emails` is the module it asks for the wording); these functions only
  build the letter, in the language of the locale, and send nothing. The preview (`mix quickslips.mail.preview`) and the
  tests use them to see an e-mail.

  How long a link works is read from Dwarpal's configuration (`sign_in.magic_link.ttl_minutes`,
  `tokens.confirm_ttl_days`, `tokens.change_email_ttl_days`), so the letter says what is true.
  """
  use Gettext, backend: QuickSlipsWeb.Gettext

  alias QuickSlips.Locales
  alias QuickSlips.Mail.Letter
  alias QuickSlipsWeb.Footer

  @doc "The e-mail that confirms a new account, in the language of `locale`. `email` is where it goes."
  def confirmation(email, url, locale \\ Locales.default()) do
    in_language(locale, fn ->
      %Letter{
        language: locale.language,
        subject: gettext("Confirm your QuickSlips account"),
        preheader: gettext("One step left: confirm your email address."),
        heading: gettext("Confirm your email address"),
        blocks:
          [
            {:text, gettext("Hello,")},
            {:text,
             gettext(
               "Welcome to QuickSlips. Confirm your email address to finish creating your account."
             )},
            {:button, gettext("Confirm my account"), url},
            {:note,
             gettext(
               "The link works once and for %{days} days. If you didn't create a QuickSlips account, ignore this email and nothing will happen.",
               days: Dwarpal.Config.get([:tokens, :confirm_ttl_days])
             )}
          ] ++ first_bills(locale),
        footer: [
          gettext(
            "You are receiving this email because %{email} was used to create a QuickSlips account.",
            email: email
          )
        ]
      }
    end)
  end

  @doc "The e-mail with the link that logs in, in the language of `locale`."
  def login(email, url, locale \\ Locales.default()) do
    in_language(locale, fn ->
      minutes = Dwarpal.Config.get([:sign_in, :magic_link, :ttl_minutes])

      %Letter{
        language: locale.language,
        subject: gettext("Your QuickSlips log-in link"),
        preheader:
          gettext("Use this link to log in. It works once, for %{minutes} minutes.",
            minutes: minutes
          ),
        heading: gettext("Log in to QuickSlips"),
        blocks: [
          {:text, gettext("Hello,")},
          {:text,
           gettext(
             "Use the button below to log in to your account. You don't need your password."
           )},
          {:button, gettext("Log in"), url},
          {:note,
           gettext(
             "The link works once and for %{minutes} minutes. If you didn't ask for it, ignore this email: nobody can log in without it.",
             minutes: minutes
           )}
        ],
        footer: [
          gettext(
            "You are receiving this email because someone asked for a log-in link for %{email} on QuickSlips.",
            email: email
          )
        ]
      }
    end)
  end

  @doc "The e-mail that confirms a new address for an account, in the language of `locale`."
  def update_email(email, url, locale \\ Locales.default()) do
    in_language(locale, fn ->
      %Letter{
        language: locale.language,
        subject: gettext("Confirm your new QuickSlips email address"),
        preheader: gettext("Confirm this address to use it for your QuickSlips account."),
        heading: gettext("Confirm your new email address"),
        blocks: [
          {:text, gettext("Hello,")},
          {:text,
           gettext(
             "You asked to change the email address of your QuickSlips account to this one. Confirm the change with the button below."
           )},
          {:button, gettext("Confirm new email address"), url},
          {:note,
           gettext(
             "The link works once and for %{days} days. If you didn't ask for this change, ignore this email and your account stays as it is.",
             days: Dwarpal.Config.get([:tokens, :change_email_ttl_days])
           )}
        ],
        footer: [
          gettext(
            "You are receiving this email because %{email} was entered as the new address of a QuickSlips account.",
            email: email
          )
        ]
      }
    end)
  end

  defp in_language(locale, build) do
    Gettext.with_locale(QuickSlipsWeb.Gettext, locale.language, build)
  end

  # A way forward for the person who has just joined: three of the most used bills, in their language and at their
  # country's pages (the same ones as the foot of the site). A language that has none of them gets no block.
  defp first_bills(locale) do
    site_url = QuickSlipsWeb.Endpoint.url()

    case locale |> Footer.popular() |> Enum.take(3) do
      [] ->
        []

      bills ->
        [
          {:links, gettext("Make your first bill"),
           for(%{label: label, to: path} <- bills, do: {label, site_url <> path})}
        ]
    end
  end
end
