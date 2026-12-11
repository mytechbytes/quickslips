defmodule QuickSlips.EmailsTest do
  # Not async: the contact address is a setting of the whole application.
  use ExUnit.Case, async: false

  import QuickSlips.SiteHelpers

  alias QuickSlips.{Emails, Locales}

  @url "https://quickslips.example/users/log-in/TOKEN"

  setup do
    put_contact_email(nil)
    :ok
  end

  defp assigns(extra),
    do:
      Map.merge(
        %{email: "person@example.com", name: "person@example.com", url: @url},
        Map.new(extra)
      )

  describe "the letters the site has" do
    test "the sign-in link is the letter of the site, as subject, text and HTML, with the address in its foot" do
      {subject, text, html} = Emails.render(:magic_link, assigns(locale: "en-IN"))

      assert subject == "Your QuickSlips log-in link"
      assert text =~ @url
      assert text =~ "person@example.com"
      assert html =~ ~s(href="#{@url}")
      assert html =~ "QuickSlips"
    end

    test "the confirmation and the change of address are letters of the site too" do
      {confirm, _text, html} = Emails.render(:confirmation, assigns(locale: "en-in"))
      assert confirm == "Confirm your QuickSlips account"
      assert html =~ @url

      {change, text, _html} =
        Emails.render(
          :change_email_instructions,
          assigns(locale: "en-in", email: "new@example.com")
        )

      assert change == "Confirm your new QuickSlips email address"
      assert text =~ "new@example.com"
    end

    test "is written in the language of the saved locale, whatever the case Dwarpal gives it" do
      english = elem(Emails.render(:magic_link, assigns(locale: "en-in")), 0)

      for code <- ["hi-IN", "es-ES", "de-de", "ja-JP", "fr-CA", "pt-BR", "zh-CN"] do
        {subject, text, html} = Emails.render(:magic_link, assigns(locale: code))

        refute subject == english, "#{code} is not in English"
        assert text =~ @url
        assert html =~ ~s(lang="#{Locales.fetch!(String.downcase(code)).language}")
      end
    end

    test "falls back to the default locale when the locale is missing, unknown or not a string" do
      expected = Emails.render(:magic_link, assigns(locale: "en-in"))

      assert Emails.render(:magic_link, assigns(locale: nil)) == expected
      assert Emails.render(:magic_link, assigns([])) == expected
      assert Emails.render(:magic_link, assigns(locale: "xx-XX")) == expected
      assert Emails.render(:magic_link, assigns(locale: 5)) == expected
    end

    test "invites a reply only when the site has a contact address" do
      {_s, _t, without} = Emails.render(:magic_link, assigns(locale: "en-in"))
      refute without =~ "Reply to this email"

      put_contact_email("help@example.com")
      {_s, _t, with_contact} = Emails.render(:magic_link, assigns(locale: "en-in"))
      assert with_contact =~ "Reply to this email"
    end
  end

  describe "every kind Dwarpal sends, in every language of the site" do
    @kinds [
      confirmation: [],
      magic_link: [],
      change_email_instructions: [],
      reset_password: [],
      lockout: [minutes: 15],
      change_email_notice: [new_email: "new.address@example.org"]
    ]

    defp render_kind(kind, extra, code),
      do: Emails.render(kind, assigns([{:locale, code} | extra]))

    for {kind, extra} <- @kinds do
      test "#{kind} renders as a subject, a text and an HTML in each locale, with nothing left of the keys" do
        english = elem(render_kind(unquote(kind), unquote(extra), "en-in"), 0)

        for locale <- Locales.live() do
          {subject, text, html} = render_kind(unquote(kind), unquote(extra), locale.code)
          where = "#{unquote(kind)} in #{locale.code}"

          assert subject != "", where
          assert html =~ ~s(<html lang="#{locale.language}"), where
          assert text =~ "person@example.com", "#{where}: the foot names the address"
          assert html =~ "person@example.com", where

          # A language other than English does not fall back to the English words
          if locale.language != "en" do
            refute subject == english, "#{where} is still in English"
          end

          for part <- [subject, text, html] do
            refute part =~ "%{", "#{where} has a placeholder left"
            refute part =~ "msgid", where
          end
        end
      end
    end

    for kind <- [:confirmation, :magic_link, :change_email_instructions, :reset_password] do
      test "#{kind} has its link in the text and as a button, in each locale" do
        for locale <- Locales.live() do
          {_subject, text, html} = render_kind(unquote(kind), [], locale.code)

          assert text =~ @url, "#{unquote(kind)} in #{locale.code}"
          assert html =~ ~s(href="#{@url}"), "#{unquote(kind)} in #{locale.code}"
        end
      end
    end

    test "the reset letter says how long the link works, from Dwarpal's configuration" do
      hours = Dwarpal.Config.get([:tokens, :reset_password_ttl_hours])
      {_subject, text, _html} = render_kind(:reset_password, [], "en-in")

      assert text =~ "#{hours} hour"
    end

    test "the lockout letter says for how many minutes, and sends the reader to reset the password" do
      {subject, text, html} = render_kind(:lockout, [minutes: 15], "en-in")
      assert subject == "Log-in with your QuickSlips password is paused"
      assert text =~ "paused for 15 minutes"
      assert text =~ "/users/reset-password"
      assert html =~ "/users/reset-password"

      {_subject, one, _html} = render_kind(:lockout, [minutes: 1], "en-in")
      assert one =~ "paused for 1 minute."

      {_subject, hindi, _html} = render_kind(:lockout, [minutes: 20], "hi-in")
      assert hindi =~ "20"
    end

    test "the notice to the old address names the new one, and says what to do if it was not the reader" do
      {subject, text, html} =
        render_kind(:change_email_notice, [new_email: "new.address@example.org"], "en-in")

      assert subject =~ "change of the email address"
      assert text =~ "new.address@example.org"
      assert html =~ "new.address@example.org"
      assert text =~ "didn't"
      assert text =~ "choose a new one"
      assert text =~ "/users/reset-password"
      # Goes to the old address, which the foot names
      assert text =~ "person@example.com"
    end

    test "the confirmation letter says nothing about a password, as it is true for accounts that have none" do
      for locale <- Locales.live() do
        {_subject, text, _html} = render_kind(:confirmation, [], locale.code)
        refute String.downcase(text) =~ "password", locale.code
      end
    end

    test "falls back to the default locale for every kind when the locale is missing or unknown" do
      for {kind, extra} <- @kinds do
        expected = Emails.render(kind, assigns([{:locale, "en-in"} | extra]))

        assert Emails.render(kind, assigns(extra)) == expected
        assert Emails.render(kind, assigns([{:locale, "xx-XX"} | extra])) == expected
      end
    end
  end

  describe "the one kind the site has no letter for" do
    test "the invitation to a workspace is the text of Dwarpal" do
      invitation =
        assigns(
          locale: "en-IN",
          workspace: "Acme",
          inviter: nil,
          expires_at: ~U[2027-01-01 00:00:00Z]
        )

      assert {subject, text} = Emails.render(:invitation, invitation)
      assert subject != ""
      assert text =~ @url
    end
  end
end
