defmodule QuickSlips.MailHeadersTest do
  # Not async: the contact address is a setting of the whole application.
  use ExUnit.Case, async: false

  import QuickSlips.SiteHelpers

  alias QuickSlips.MailHeaders
  alias Swoosh.Email

  defp email(from \\ {"QuickSlips", "no-reply@mail.example.test"}) do
    Email.new() |> Email.to("person@example.test") |> Email.from(from) |> Email.subject("Hello")
  end

  setup do
    put_contact_email(nil)
    :ok
  end

  test "says that a program wrote the e-mail, so robots do not answer" do
    prepared = MailHeaders.prepare(email(), :magic_link, %{})

    assert prepared.headers["Auto-Submitted"] == "auto-generated"
    assert prepared.headers["X-Auto-Response-Suppress"] == "OOF, AutoReply"
  end

  test "has a Message-ID on the domain of the sender that never repeats, and a Date in UTC" do
    first = MailHeaders.prepare(email(), :magic_link, %{})
    second = MailHeaders.prepare(email(), :magic_link, %{})

    assert first.headers["Message-ID"] =~ ~r/\A<[0-9a-f]{32}@mail\.example\.test>\z/
    refute first.headers["Message-ID"] == second.headers["Message-ID"]
    assert first.headers["Date"] =~ ~r/ \d\d:\d\d:\d\d \+0000\z/
  end

  test "keeps the From, To and subject that Dwarpal built" do
    prepared = MailHeaders.prepare(email(), :confirmation, %{})

    assert prepared.from == {"QuickSlips", "no-reply@mail.example.test"}
    assert prepared.to == [{"", "person@example.test"}]
    assert prepared.subject == "Hello"
  end

  test "has a Reply-To only when the site has a contact address" do
    assert MailHeaders.prepare(email(), :magic_link, %{}).reply_to == nil

    put_contact_email("help@example.com")
    assert MailHeaders.prepare(email(), :magic_link, %{}).reply_to == {"", "help@example.com"}
  end

  test "has none of the headers of advertising" do
    prepared = MailHeaders.prepare(email(), :magic_link, %{})

    for header <- ["List-Unsubscribe", "List-Unsubscribe-Post", "Precedence", "X-Mailer"] do
      refute Map.has_key?(prepared.headers, header)
    end
  end

  test "is the hook of Dwarpal's e-mails: a built message goes out with the headers" do
    assert Dwarpal.Config.get([:email, :hook]) == MailHeaders
    assert Dwarpal.Config.get([:email, :templates]) == QuickSlips.Emails
  end
end
