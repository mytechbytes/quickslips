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

  describe "a kind the site has no letter for" do
    test "is the text of Dwarpal, in the language of the locale it knows, and in English for one it does not" do
      assert {subject, text} = Emails.render(:reset_password, assigns(locale: "en-IN"))
      assert subject != ""
      assert text =~ @url

      assert {_subject, _text} = Emails.render(:reset_password, assigns(locale: "hi-IN"))
      assert {english, _} = Emails.render(:reset_password, assigns(locale: "ja-JP"))
      assert english == elem(Emails.render(:reset_password, assigns(locale: "en-IN")), 0)
    end

    test "covers the lockout, too" do
      assert {subject, text} = Emails.render(:lockout, assigns(locale: "en-IN", minutes: 15))
      assert subject != ""
      assert text =~ "15"
    end
  end
end
