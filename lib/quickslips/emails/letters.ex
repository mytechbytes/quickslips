defmodule QuickSlips.Emails.Letters do
  @moduledoc """
  The e-mails about an account: confirming it, logging in with a link, resetting the password, the pause after wrong
  passwords, and changing the address (the letter to the new address and the notice to the old one).

  Each one is described as a `QuickSlips.Mail.Letter` in the language the person chose on the site, and printed and sent
  by `QuickSlips.Mail`, which gives all the e-mails of the site the same look, the same sender and the same headers.
  Dwarpal builds and sends the e-mails (`QuickSlips.Emails` is the module it asks for the wording); these functions only
  build the letter, in the language of the locale, and send nothing. The preview (`mix quickslips.mail.preview`) and the
  tests use them to see an e-mail.

  How long a link works is read from Dwarpal's configuration (`sign_in.magic_link.ttl_minutes`,
  `tokens.confirm_ttl_days`, `tokens.change_email_ttl_days`, `tokens.reset_password_ttl_hours`), so the letter says what is
  true.

  The confirmation letter says nothing about a password: Dwarpal does not tell the letter whether the account has one
  (a person who signed up with Google or Microsoft has none), so any sentence about it would be wrong for one of them.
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

  @doc "The e-mail with the link that sets a new password, in the language of `locale`."
  def reset_password(email, url, locale \\ Locales.default()) do
    in_language(locale, fn ->
      hours = Dwarpal.Config.get([:tokens, :reset_password_ttl_hours])

      %Letter{
        language: locale.language,
        subject: gettext("Reset your QuickSlips password"),
        preheader:
          ngettext(
            "Use this link to choose a new password. It works once, for %{count} hour.",
            "Use this link to choose a new password. It works once, for %{count} hours.",
            hours
          ),
        heading: gettext("Reset your password"),
        blocks: [
          {:text, gettext("Hello,")},
          {:text,
           gettext(
             "Someone asked to reset the password of your QuickSlips account. Choose a new password with the button below."
           )},
          {:button, gettext("Choose a new password"), url},
          {:note,
           ngettext(
             "The link works once and for %{count} hour. If you didn't ask for it, ignore this email: your password stays as it is.",
             "The link works once and for %{count} hours. If you didn't ask for it, ignore this email: your password stays as it is.",
             hours
           )}
        ],
        footer: [
          gettext(
            "You are receiving this email because someone asked to reset the password of the QuickSlips account for %{email}.",
            email: email
          )
        ]
      }
    end)
  end

  @doc """
  The notice that logging in with a password is paused, after too many wrong passwords, for `minutes`. It has no link of
  Dwarpal's: the buttons go to the reset page of the site.
  """
  def lockout(email, minutes, locale \\ Locales.default()) do
    in_language(locale, fn ->
      %Letter{
        language: locale.language,
        subject: gettext("Log-in with your QuickSlips password is paused"),
        preheader:
          ngettext(
            "Too many wrong passwords. Password log-in is paused for %{count} minute.",
            "Too many wrong passwords. Password log-in is paused for %{count} minutes.",
            minutes
          ),
        heading: gettext("Password log-in is paused"),
        blocks: [
          {:text, gettext("Hello,")},
          {:text,
           ngettext(
             "The wrong password was entered several times in a row for your QuickSlips account. To keep the account safe, logging in with the password is paused for %{count} minute.",
             "The wrong password was entered several times in a row for your QuickSlips account. To keep the account safe, logging in with the password is paused for %{count} minutes.",
             minutes
           )},
          {:text,
           gettext(
             "Meanwhile you can still log in with an email link. If you don't remember the password, choose a new one."
           )},
          {:button, gettext("Choose a new password"),
           QuickSlipsWeb.Endpoint.url() <> "/users/reset-password"},
          {:note,
           gettext(
             "If it was you, wait and try again, or use the button. If it wasn't you, choose a new password now, so that nobody can guess it."
           )}
        ],
        footer: [
          gettext(
            "You are receiving this email because logging in with a password was paused for the QuickSlips account of %{email}.",
            email: email
          )
        ]
      }
    end)
  end

  @doc """
  The notice to the OLD address that a new address was asked for, in the language of `locale`. `email` is the old
  address, where it goes. Dwarpal sends it when the change is asked for, not when it is done: the address changes only
  when the link sent to `new_email` is opened.
  """
  def change_email_notice(email, new_email, locale \\ Locales.default()) do
    in_language(locale, fn ->
      %Letter{
        language: locale.language,
        subject:
          gettext("A change of the email address of your QuickSlips account was requested"),
        preheader:
          gettext(
            "Someone asked to change it to %{new_email}. Nothing changes until that address confirms.",
            new_email: new_email
          ),
        heading: gettext("Change of email address requested"),
        blocks: [
          {:text, gettext("Hello,")},
          {:text,
           gettext(
             "A change of the email address of your QuickSlips account to %{new_email} was requested. Nothing changes until the link we sent to that address is opened.",
             new_email: new_email
           )},
          {:note,
           gettext(
             "If you asked for this, you don't need to do anything here. If you didn't, ignore the link: your address stays as it is. Somebody may know your password, though, so choose a new one now."
           )},
          {:button, gettext("Choose a new password"),
           QuickSlipsWeb.Endpoint.url() <> "/users/reset-password"}
        ],
        footer: [
          gettext(
            "You are receiving this email because a new email address was asked for the QuickSlips account that uses %{email}.",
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
