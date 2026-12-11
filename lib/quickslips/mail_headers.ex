defmodule QuickSlips.MailHeaders do
  @moduledoc """
  The headers of the e-mails that Dwarpal builds (`config :dwarpal, email: [hook: QuickSlips.MailHeaders]`): the same
  ones `QuickSlips.Mail.deliver/3` puts on every e-mail of the site.

    * `Auto-Submitted`, `X-Auto-Response-Suppress`, `Message-ID` on the domain of the sender and `Date` in UTC, from
      `QuickSlips.Mail.put_headers/2` (one place for both);
    * a `Reply-To` when the site has a contact address (`CONTACT_EMAIL`), none otherwise.
  """
  @behaviour Dwarpal.Email.Hook

  alias QuickSlips.{Mail, Site}
  alias Swoosh.Email

  @impl true
  def prepare(%Email{from: from} = email, _kind, _assigns) do
    email
    |> Mail.put_headers(from || Mail.sender())
    |> reply_to(Site.contact_email())
  end

  defp reply_to(email, nil), do: email
  defp reply_to(email, address), do: Email.reply_to(email, address)
end
