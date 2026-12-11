defmodule QuickSlips.Cutover.Users do
  @moduledoc """
  The old `users` rows, as `Dwarpal.Import.users/2` wants them. Used by the preflight report (to ask Dwarpal what it
  would refuse) and by the cutover itself (to import them), so both see the same rows.
  """
  alias QuickSlips.Repo

  @locale "en-in"

  @doc """
  One import row per user, oldest first. `external_id` is the old id, the e-mail is as it is stored (a lower-case or
  mixed-case address is kept: the column is case-insensitive in both tables), the hash is kept as it is (bcrypt: Dwarpal
  checks it and moves it to Argon2 at the first sign-in), a Google identity comes from `google_uid`. The old table has no
  locale, so every user gets `en-in`. A Microsoft identity cannot be moved (Ueberauth's id is not the `sub` Dwarpal stores).
  """
  def rows do
    %{rows: rows} =
      Repo.query!("""
      SELECT id, email, hashed_password, confirmed_at, name, avatar_url, google_uid, inserted_at
      FROM users
      ORDER BY id
      """)

    Enum.map(rows, fn [id, email, hash, confirmed_at, name, avatar_url, google_uid, inserted_at] ->
      %{
        external_id: id,
        email: email,
        hashed_password: hash,
        confirmed_at: utc(confirmed_at),
        name: name,
        avatar_url: avatar_url,
        locale: @locale,
        inserted_at: utc(inserted_at),
        identities: identities(google_uid, email)
      }
    end)
  end

  defp identities(nil, _email), do: []

  defp identities(google_uid, email),
    do: [%{provider: :google, uid: google_uid, email: email, email_verified: true}]

  # The columns are `timestamp(0)` without a zone (Ecto's `utc_datetime`), so they come back as naive times in UTC.
  defp utc(nil), do: nil
  defp utc(%NaiveDateTime{} = naive), do: DateTime.from_naive!(naive, "Etc/UTC")
  defp utc(%DateTime{} = datetime), do: datetime
end
