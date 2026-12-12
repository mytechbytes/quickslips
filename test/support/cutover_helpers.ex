defmodule QuickSlips.CutoverHelpers do
  @moduledoc """
  For the tests of `QuickSlips.Cutover`. They must keep working after the cutover has changed the real tables, so they
  never touch them: each test makes a throwaway Postgres schema, puts it in front of `public` on the `search_path` and
  builds the OLD tables there (the definitions of the migrations of QuickSlips, as they were before Dwarpal). The cutover
  code names its tables without a schema, so it finds these. Everything is inside the test's sandbox transaction, so it
  all goes away at the end of the test.

  The tests that use this must not be `async`: the cutover takes a lock on `dwarpal_users`.
  """
  import ExUnit.Callbacks, only: [on_exit: 1]

  alias QuickSlips.Repo

  @ddl [
    """
    CREATE TABLE users (
      id bigserial PRIMARY KEY,
      email citext NOT NULL,
      hashed_password varchar(255),
      confirmed_at timestamp(0),
      inserted_at timestamp(0) NOT NULL,
      updated_at timestamp(0) NOT NULL,
      google_uid varchar(255),
      name varchar(255),
      avatar_url text,
      microsoft_uid varchar(255)
    )
    """,
    "CREATE UNIQUE INDEX users_email_index ON users (email)",
    "CREATE UNIQUE INDEX users_google_uid_index ON users (google_uid)",
    "CREATE UNIQUE INDEX users_microsoft_uid_index ON users (microsoft_uid)",
    """
    CREATE TABLE users_tokens (
      id bigserial PRIMARY KEY,
      user_id bigint NOT NULL,
      token bytea NOT NULL,
      context varchar(255) NOT NULL,
      sent_to varchar(255),
      authenticated_at timestamp(0),
      inserted_at timestamp(0) NOT NULL
    )
    """,
    "ALTER TABLE users_tokens ADD CONSTRAINT users_tokens_user_id_fkey FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE",
    "CREATE INDEX users_tokens_user_id_index ON users_tokens (user_id)",
    "CREATE UNIQUE INDEX users_tokens_context_token_index ON users_tokens (context, token)",
    """
    CREATE TABLE signatures (
      id bigserial PRIMARY KEY,
      user_id bigint NOT NULL,
      name varchar(255) NOT NULL,
      path varchar(255) NOT NULL,
      inserted_at timestamp(0) NOT NULL,
      updated_at timestamp(0) NOT NULL
    )
    """,
    "ALTER TABLE signatures ADD CONSTRAINT signatures_user_id_fkey FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE",
    "CREATE UNIQUE INDEX signatures_user_id_lower_name_index ON signatures (user_id, lower(name))",
    """
    CREATE TABLE stamps (
      id bigserial PRIMARY KEY,
      user_id bigint NOT NULL,
      name varchar(255) NOT NULL,
      path varchar(255) NOT NULL,
      inserted_at timestamp(0) NOT NULL,
      updated_at timestamp(0) NOT NULL
    )
    """,
    "ALTER TABLE stamps ADD CONSTRAINT stamps_user_id_fkey FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE",
    "CREATE UNIQUE INDEX stamps_user_id_lower_name_index ON stamps (user_id, lower(name))",
    """
    CREATE TABLE businesses (
      id bigserial PRIMARY KEY,
      name varchar(255),
      address text,
      gstin varchar(255),
      user_id bigint,
      inserted_at timestamp(0) NOT NULL,
      updated_at timestamp(0) NOT NULL,
      logo_path varchar(255),
      signature_id bigint
    )
    """,
    "ALTER TABLE businesses ADD CONSTRAINT businesses_user_id_fkey FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE",
    "ALTER TABLE businesses ADD CONSTRAINT businesses_signature_id_fkey FOREIGN KEY (signature_id) REFERENCES signatures (id) ON DELETE SET NULL",
    "CREATE INDEX businesses_user_id_index ON businesses (user_id)",
    "CREATE INDEX businesses_signature_id_index ON businesses (signature_id)",
    """
    CREATE TABLE documents (
      id bigserial PRIMARY KEY,
      slug varchar(255) NOT NULL,
      template varchar(255) NOT NULL,
      title varchar(255) NOT NULL,
      data jsonb NOT NULL DEFAULT '{}',
      user_id bigint NOT NULL,
      business_id bigint,
      inserted_at timestamp(0) NOT NULL,
      updated_at timestamp(0) NOT NULL,
      language varchar(255) NOT NULL DEFAULT 'en',
      options jsonb NOT NULL DEFAULT '{}',
      signature_id bigint,
      stamp_id bigint,
      stamp_system varchar(255),
      driver_signature_id bigint
    )
    """,
    "ALTER TABLE documents ADD CONSTRAINT documents_user_id_fkey FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE",
    "ALTER TABLE documents ADD CONSTRAINT documents_business_id_fkey FOREIGN KEY (business_id) REFERENCES businesses (id) ON DELETE SET NULL",
    "ALTER TABLE documents ADD CONSTRAINT documents_signature_id_fkey FOREIGN KEY (signature_id) REFERENCES signatures (id) ON DELETE SET NULL",
    "ALTER TABLE documents ADD CONSTRAINT documents_stamp_id_fkey FOREIGN KEY (stamp_id) REFERENCES stamps (id) ON DELETE SET NULL",
    "ALTER TABLE documents ADD CONSTRAINT documents_driver_signature_id_fkey FOREIGN KEY (driver_signature_id) REFERENCES signatures (id) ON DELETE SET NULL",
    "CREATE INDEX documents_user_id_inserted_at_index ON documents (user_id, inserted_at)",
    "CREATE INDEX documents_business_id_index ON documents (business_id)",
    "CREATE INDEX documents_signature_id_index ON documents (signature_id)",
    "CREATE INDEX documents_stamp_id_index ON documents (stamp_id)",
    """
    CREATE TABLE saved_entries (
      id bigserial PRIMARY KEY,
      user_id bigint NOT NULL,
      key varchar(255) NOT NULL,
      name varchar(255) NOT NULL,
      data jsonb NOT NULL DEFAULT '{}',
      inserted_at timestamp(0) NOT NULL,
      updated_at timestamp(0) NOT NULL
    )
    """,
    "ALTER TABLE saved_entries ADD CONSTRAINT saved_entries_user_id_fkey FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE",
    "CREATE UNIQUE INDEX saved_entries_user_id_key_lower_name_index ON saved_entries (user_id, key, lower(name))",
    """
    CREATE TABLE contact_messages (
      id bigserial PRIMARY KEY,
      reference varchar(255) NOT NULL,
      topic varchar(255) NOT NULL,
      name varchar(255),
      email varchar(255) NOT NULL,
      message text NOT NULL,
      locale varchar(255),
      page varchar(255),
      status varchar(255) NOT NULL DEFAULT 'new',
      user_id bigint,
      owner_notified_at timestamp(0),
      confirmation_sent_at timestamp(0),
      inserted_at timestamp(0) NOT NULL,
      updated_at timestamp(0) NOT NULL
    )
    """,
    "ALTER TABLE contact_messages ADD CONSTRAINT contact_messages_user_id_fkey FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE SET NULL",
    "CREATE UNIQUE INDEX contact_messages_reference_index ON contact_messages (reference)",
    "CREATE INDEX contact_messages_user_id_index ON contact_messages (user_id)",
    "CREATE INDEX contact_messages_status_inserted_at_index ON contact_messages (status, inserted_at)"
  ]

  @doc """
  Makes the throwaway schema with the old tables and puts it first on the search path (for this test's transaction).
  Also points the uploads folder at a folder of this test, which is removed at the end. Returns the folder.
  """
  def old_schema! do
    schema = "cutover_test_#{System.unique_integer([:positive])}"
    Repo.query!("CREATE SCHEMA #{schema}")
    Repo.query!("SET LOCAL search_path TO #{schema}, public")
    Enum.each(@ddl, &Repo.query!/1)

    root =
      Path.join(System.tmp_dir!(), "quickslips-cutover-#{System.unique_integer([:positive])}")

    File.mkdir_p!(root)
    previous = Application.fetch_env!(:quickslips, :uploads_dir)
    Application.put_env(:quickslips, :uploads_dir, root)

    on_exit(fn ->
      Application.put_env(:quickslips, :uploads_dir, previous)
      File.rm_rf(root)
    end)

    root
  end

  @password "correct horse battery"

  @doc "The password that every seeded user with a password has."
  def password, do: @password

  @doc """
  Seeds a small, realistic old database and returns a map of what it holds: user ids by name, and the passwords' hash
  (bcrypt, at the low cost of the tests).

    * `alice`: a password, confirmed, a Google sign-in, rows in every table, a pending session token;
    * `bob`: a password, confirmed, rows in every table, with a business and a signature of the same name as alice's;
    * `carol`: no password (only Google), confirmed, one contact message;
    * `dan`: a password, not confirmed, one saved entry;
    * `erin`: no rows at all;
    * `Frank@Example.COM`: an address with capitals, as stored;
    * a business with no user, and a contact message with no user.
  """
  def seed! do
    hash = Bcrypt.hash_pwd_salt(@password)
    t = "now() AT TIME ZONE 'utc'"

    user = fn email, hash, confirmed?, google, name ->
      insert!(
        "users (email, hashed_password, confirmed_at, google_uid, name, inserted_at, updated_at)",
        [email, hash, (confirmed? && true) || nil, google, name],
        "$1, $2, CASE WHEN $3::boolean THEN now() AT TIME ZONE 'utc' END, $4, $5, now() AT TIME ZONE 'utc' - interval '30 days', #{t}"
      )
    end

    alice = user.("alice@example.com", hash, true, "google-alice", "Alice")
    bob = user.("bob@example.com", hash, true, nil, "Bob")
    carol = user.("carol@example.com", nil, true, "google-carol", nil)
    dan = user.("dan@example.com", hash, false, nil, nil)
    erin = user.("erin@example.com", hash, true, nil, nil)
    frank = user.("Frank@Example.COM", hash, true, nil, nil)

    row = fn table_and_columns, values ->
      placeholders = values |> Enum.with_index(1) |> Enum.map_join(", ", fn {_, i} -> "$#{i}" end)
      insert!(table_and_columns, values, "#{placeholders}, #{t}, #{t}")
    end

    Repo.query!(
      "INSERT INTO users_tokens (user_id, token, context, inserted_at) VALUES ($1, $2, 'session', #{t})",
      [alice, :crypto.strong_rand_bytes(32)]
    )

    sig_alice =
      row.("signatures (user_id, name, path, inserted_at, updated_at)", [
        alice,
        "Alice",
        "#{alice}/aaaaaaaaaaaaaaaa.png"
      ])

    sig_bob =
      row.("signatures (user_id, name, path, inserted_at, updated_at)", [
        bob,
        "Alice",
        "#{bob}/bbbbbbbbbbbbbbbb.png"
      ])

    stamp_alice =
      row.("stamps (user_id, name, path, inserted_at, updated_at)", [
        alice,
        "Seal",
        "#{alice}/cccccccccccccccc.png"
      ])

    row.("stamps (user_id, name, path, inserted_at, updated_at)", [
      bob,
      "Seal",
      "#{bob}/dddddddddddddddd.jpg"
    ])

    biz_alice =
      row.("businesses (user_id, name, logo_path, signature_id, inserted_at, updated_at)", [
        alice,
        "Sunrise Fuel",
        "#{alice}/eeeeeeeeeeeeeeee.png",
        sig_alice
      ])

    row.("businesses (user_id, name, inserted_at, updated_at)", [alice, "Second shop"])

    biz_bob =
      row.("businesses (user_id, name, logo_path, signature_id, inserted_at, updated_at)", [
        bob,
        "Sunrise Fuel",
        "#{bob}/ffffffffffffffff.png",
        sig_bob
      ])

    row.("businesses (user_id, name, inserted_at, updated_at)", [nil, "Nobody's business"])

    for n <- 1..3 do
      row.(
        "documents (user_id, slug, template, title, business_id, signature_id, stamp_id, inserted_at, updated_at)",
        [alice, "fuel-bill", "classic", "Bill #{n}", biz_alice, sig_alice, stamp_alice]
      )
    end

    row.(
      "documents (user_id, slug, template, title, business_id, signature_id, inserted_at, updated_at)",
      [bob, "fuel-bill", "classic", "Bob's bill", biz_bob, sig_bob]
    )

    for {user, name} <- [
          {alice, "Driver one"},
          {alice, "Driver two"},
          {bob, "Driver one"},
          {dan, "Cook"}
        ] do
      row.("saved_entries (user_id, key, name, inserted_at, updated_at)", [
        user,
        "driver-salary-receipt/business",
        name
      ])
    end

    message = fn reference, user, email ->
      row.(
        "contact_messages (reference, topic, email, message, user_id, inserted_at, updated_at)",
        [reference, "general", email, "Hello", user]
      )
    end

    message.("AAAA-0001", alice, "alice@example.com")
    message.("AAAA-0002", carol, "carol@example.com")
    message.("AAAA-0003", nil, "visitor@example.com")

    %{alice: alice, bob: bob, carol: carol, dan: dan, erin: erin, frank: frank}
  end

  defp insert!(table_and_columns, values, placeholders) do
    %{rows: [[id]]} =
      Repo.query!(
        "INSERT INTO #{table_and_columns} VALUES (#{placeholders}) RETURNING id",
        values
      )

    id
  end

  @doc "Puts the files of the seeded rows on disk, under the uploads folder."
  def seed_files!(root, ids) do
    for {folder, file} <- [
          {ids.alice, "aaaaaaaaaaaaaaaa.png"},
          {ids.alice, "cccccccccccccccc.png"},
          {ids.alice, "eeeeeeeeeeeeeeee.png"},
          {ids.bob, "bbbbbbbbbbbbbbbb.png"},
          {ids.bob, "dddddddddddddddd.jpg"},
          {ids.bob, "ffffffffffffffff.png"}
        ] do
      File.mkdir_p!(Path.join(root, to_string(folder)))
      File.write!(Path.join([root, to_string(folder), file]), "picture")
    end

    :ok
  end

  @doc """
  What the old schema holds, as plain data: every row of every table, and the definition of every index and
  constraint. Two snapshots are equal when nothing changed.
  """
  def snapshot do
    tables =
      for table <-
            ~w(users users_tokens signatures stamps businesses documents saved_entries contact_messages),
          into: %{} do
        %{rows: rows} = Repo.query!("SELECT t::text FROM #{table} t ORDER BY id")
        {table, rows}
      end

    %{rows: indexes} =
      Repo.query!(
        "SELECT indexname, regexp_replace(indexdef, 'cutover_test_[0-9]+', 'S', 'g') FROM pg_indexes WHERE schemaname = current_schema() ORDER BY 1"
      )

    %{rows: constraints} =
      Repo.query!("""
      SELECT conrelid::regclass::text, conname, pg_get_constraintdef(oid)
      FROM pg_constraint WHERE connamespace = current_schema()::regnamespace ORDER BY 1, 2
      """)

    %{tables: tables, indexes: indexes, constraints: constraints}
  end

  @doc "The names of the tables of the throwaway schema."
  def table_names do
    %{rows: rows} =
      Repo.query!(
        "SELECT table_name FROM information_schema.tables WHERE table_schema = current_schema() ORDER BY 1"
      )

    List.flatten(rows)
  end
end
