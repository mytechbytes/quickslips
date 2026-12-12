defmodule QuickSlips.AccountLettersTest do
  # Not async: the Swoosh test adapter delivers to the process of the test, and the accounts are made through the
  # shared Dwarpal configuration.
  use QuickSlips.DataCase, async: false

  import QuickSlips.AccountsFixtures
  import Swoosh.TestAssertions

  alias Dwarpal.Accounts

  describe "the letters Dwarpal sends, sent through the site's templates" do
    test "a reset link comes as the site's letter, in the language saved on the account" do
      user = user_fixture(%{locale: "es-es"})

      {:ok, _} =
        Accounts.deliver_user_reset_password_instructions(
          user,
          &"https://example.test/reset/#{&1}"
        )

      assert_email_sent(fn email ->
        email.to == [{"", user.email}] and
          email.subject == "Restablece tu contraseña de QuickSlips" and
          email.html_body =~ ~s(<html lang="es") and
          email.text_body =~ "https://example.test/reset/" and
          email.text_body =~ user.email and
          email.from == {"QuickSlips", Application.fetch_env!(:quickslips, :mail_from)}
      end)
    end

    test "a reset link for an account with no saved language comes in the default language" do
      user = user_fixture()

      {:ok, _} =
        Accounts.deliver_user_reset_password_instructions(
          user,
          &"https://example.test/reset/#{&1}"
        )

      assert_email_sent(subject: "Reset your QuickSlips password")
    end

    test "the lockout notice is sent when the wrong passwords lock the account, with the length of the pause" do
      user = user_fixture(%{locale: "de-de"})
      max = Dwarpal.Config.get([:lockout, :max_attempts])
      minutes = Dwarpal.Config.get([:lockout, :duration_minutes])

      for _ <- 1..max do
        assert {:error, :invalid_credentials} =
                 Accounts.authenticate(user.email, "not the password", ip: "198.51.100.9")
      end

      assert_email_sent(fn email ->
        email.to == [{"", user.email}] and
          email.subject == "Die Anmeldung mit Ihrem QuickSlips-Passwort ist pausiert" and
          email.text_body =~ "#{minutes} Minuten" and
          email.html_body =~ ~s(<html lang="de")
      end)
    end

    test "the notice of a new address goes to the OLD address, and the instructions to the new one" do
      user = user_fixture(%{locale: "fr-fr"})
      new_email = unique_user_email()

      assert {:ok, ^new_email} =
               Accounts.request_user_email_change(
                 user,
                 valid_user_password(),
                 %{email: new_email},
                 &"https://example.test/confirm/#{&1}"
               )

      assert_email_sent(fn email ->
        email.to == [{"", user.email}] and
          email.subject ==
            "Un changement d'adresse e-mail de votre compte QuickSlips a été demandé" and
          email.text_body =~ new_email
      end)

      assert_email_sent(fn email ->
        email.to == [{"", new_email}] and
          email.subject == "Confirmez votre nouvelle adresse e-mail QuickSlips"
      end)
    end
  end
end
