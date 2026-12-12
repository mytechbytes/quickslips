defmodule QuickSlips.CutoverTest do
  # Not async: the cutover locks `dwarpal_users`, and the uploads folder is a setting of the whole application.
  use QuickSlips.DataCase, async: false

  import QuickSlips.CutoverHelpers

  alias QuickSlips.Cutover

  @owned ~w(businesses documents signatures stamps saved_entries contact_messages)

  setup do
    root = old_schema!()
    ids = seed!()
    seed_files!(root, ids)
    %{root: root, ids: ids}
  end

  defp scalar(sql, params \\ []) do
    %{rows: [[value]]} = Repo.query!(sql, params)
    value
  end

  defp new_id(email), do: scalar("SELECT id::text FROM dwarpal_users WHERE email = $1", [email])

  defp run!(dry_run?) do
    {:ok, result} = Cutover.run(dry_run: dry_run?)
    result
  end

  describe "report/0" do
    test "counts what the cutover will move", %{ids: ids} do
      report = Cutover.report()

      assert report.state == :pending

      assert report.users == %{
               total: 6,
               with_password: 5,
               unconfirmed: 1,
               with_google: 2,
               with_microsoft: 0
             }

      assert report.owned == %{
               "businesses" => 4,
               "documents" => 4,
               "signatures" => 2,
               "stamps" => 2,
               "saved_entries" => 4,
               "contact_messages" => 3
             }

      assert report.without_user == %{"businesses" => 1, "contact_messages" => 1}
      assert report.warnings.microsoft_users == 0
      assert report.warnings.dwarpal_users_already == 0
      assert report.blocking == []
      assert ids.alice in 1..1_000_000
    end

    test "finds nothing wrong in the seeded data, files included", %{root: root, ids: ids} do
      # The folders and files that the rows name are on disk, and nothing else is.
      assert %{missing_files: [], unreferenced_files: [], folders_without_user: []} =
               Cutover.report().warnings.uploads

      assert File.dir?(Path.join(root, to_string(ids.alice)))
    end

    test "only reads: the old schema is the same afterwards" do
      before = snapshot()
      Cutover.report()
      assert snapshot() == before
    end

    test "says how many people use Microsoft: that is a decision" do
      Repo.query!("UPDATE users SET microsoft_uid = 'ms-1' WHERE email = 'bob@example.com'")

      report = Cutover.report()
      assert report.users.with_microsoft == 1
      assert report.warnings.microsoft_users == 1
    end

    test "blocks on addresses that differ only by case" do
      Repo.query!("DROP INDEX users_email_index")

      Repo.query!(
        "INSERT INTO users (email, inserted_at, updated_at) VALUES ('ALICE@example.com', now(), now())"
      )

      report = Cutover.report()
      assert [[_, _]] = report.anomalies.case_collisions
      assert :case_collisions in report.blocking
    end

    test "blocks on what Dwarpal would refuse: a bad address, a name that is too long" do
      Repo.query!(
        "INSERT INTO users (email, inserted_at, updated_at) VALUES ('not-an-address', now(), now())"
      )

      Repo.query!("UPDATE users SET name = repeat('n', 200) WHERE email = 'dan@example.com'")

      report = Cutover.report()
      assert :import_refusals in report.blocking
      assert length(report.anomalies.import_refusals) == 2
    end

    test "blocks on a hash that is not bcrypt" do
      Repo.query!(
        "UPDATE users SET hashed_password = 'plain-text' WHERE email = 'erin@example.com'"
      )

      report = Cutover.report()
      assert :non_bcrypt_hashes in report.blocking
      assert [_] = report.anomalies.non_bcrypt_hashes
    end

    test "blocks on rows whose user is missing, and on a path of another folder" do
      Repo.query!("ALTER TABLE stamps DROP CONSTRAINT stamps_user_id_fkey")
      Repo.query!("UPDATE stamps SET user_id = 99999 WHERE name = 'Seal' AND path LIKE '%cccc%'")

      Repo.query!(
        "UPDATE signatures SET path = '12345/zzzzzzzzzzzzzzzz.png' WHERE path LIKE '%bbbb%'"
      )

      report = Cutover.report()
      assert report.anomalies.orphan_rows == %{"stamps" => 1}
      assert report.anomalies.paths_without_owner["signatures"] == 1
      assert report.anomalies.paths_without_owner["stamps"] == 1
      assert [:orphan_rows, :paths_without_owner] -- report.blocking == []
    end

    test "warns about files that are missing, files that no row names, and folders of nobody", %{
      root: root,
      ids: ids
    } do
      File.rm!(Path.join([root, to_string(ids.bob), "bbbbbbbbbbbbbbbb.png"]))
      File.write!(Path.join([root, to_string(ids.alice), "stray0000000000.png"]), "x")
      File.mkdir_p!(Path.join(root, "424242"))
      File.write!(Path.join([root, "424242", "gone.png"]), "x")

      uploads = Cutover.report().warnings.uploads
      assert uploads.missing_files == ["#{ids.bob}/bbbbbbbbbbbbbbbb.png"]
      assert "#{ids.alice}/stray0000000000.png" in uploads.unreferenced_files
      assert uploads.folders_without_user == ["424242"]
      # These are for a person to read, they do not stop the cutover.
      assert Cutover.report().blocking == []
    end

    test "format/1 gives text a person can read" do
      text = Cutover.format(Cutover.report())

      assert text =~ "Cutover preflight"
      assert text =~ "Users: total 6"
      assert text =~ "Blocking problems: none"
    end
  end

  describe "run(dry_run: true)" do
    test "does all of it and rolls it back: the old schema is exactly as it was" do
      before = snapshot()
      tables_before = table_names()

      result = run!(true)

      assert result.dry_run
      refute result.changed
      assert result.users == 6
      assert result.tables["signatures"] == %{rows: 2, with_owner: 2, paths_rewritten: 2}

      assert snapshot() == before
      assert table_names() == tables_before
      assert scalar("SELECT count(*) FROM dwarpal_users") == 0
      assert Cutover.user_map() == %{}
    end
  end

  describe "run(dry_run: false)" do
    setup %{ids: ids} do
      %{result: run!(false), ids: ids}
    end

    test "says what it did", %{result: result} do
      assert result.changed
      refute result.dry_run
      assert result.users == 6
      assert result.legacy == [{"users", "legacy_users"}, {"users_tokens", "legacy_users_tokens"}]
      assert result.tables["businesses"] == %{rows: 4, with_owner: 3, paths_rewritten: 2}
      assert result.tables["documents"].rows == 4
    end

    test "keeps the map of old ids to new ones, and it stays", %{ids: ids} do
      map = Cutover.user_map()

      assert map_size(map) == 6
      assert map |> Map.values() |> Enum.uniq() |> length() == 6
      assert map[ids.alice] == new_id("alice@example.com")
      assert map[ids.erin] == new_id("erin@example.com")
      assert {:ok, _} = Ecto.UUID.cast(map[ids.bob])
    end

    test "imports every user as Dwarpal wants them", %{ids: ids} do
      assert scalar("SELECT count(*) FROM dwarpal_users") == 6

      %{rows: [[locale, name, confirmed?, hash]]} =
        Repo.query!(
          "SELECT locale, name, confirmed_at IS NOT NULL, hashed_password FROM dwarpal_users WHERE email = 'alice@example.com'"
        )

      assert locale == "en-in"
      assert name == "Alice"
      assert confirmed?
      assert String.starts_with?(hash, "$2")

      # The unconfirmed one stays unconfirmed, the one with no password has none, a capital in an address is kept.
      assert scalar(
               "SELECT confirmed_at IS NULL FROM dwarpal_users WHERE email = 'dan@example.com'"
             )

      assert scalar(
               "SELECT hashed_password IS NULL FROM dwarpal_users WHERE email = 'carol@example.com'"
             )

      assert new_id("frank@example.com") == Cutover.user_map()[ids.frank]

      # Dates are kept: the old accounts were made thirty days ago.
      assert scalar(
               "SELECT inserted_at < now() - interval '29 days' FROM dwarpal_users WHERE email = 'bob@example.com'"
             )
    end

    test "gives Google sign-ins to the people who had them" do
      assert scalar("SELECT count(*) FROM dwarpal_identities") == 2

      assert scalar("""
             SELECT provider || ':' || provider_uid FROM dwarpal_identities i
             JOIN dwarpal_users u ON u.id = i.user_id WHERE u.email = 'alice@example.com'
             """) == "google:google-alice"
    end

    test "lets people sign in with the old password, and moves the hash to Argon2" do
      for email <- [
            "alice@example.com",
            "bob@example.com",
            "erin@example.com",
            "Frank@Example.COM"
          ] do
        assert scalar("SELECT hashed_password LIKE '$2%' FROM dwarpal_users WHERE email = $1", [
                 email
               ])

        assert {:ok, user} = Dwarpal.Accounts.authenticate(email, password(), ip: "203.0.113.5")
        assert String.starts_with?(Repo.reload!(user).hashed_password, "$argon2")
      end

      assert {:error, :invalid_credentials} =
               Dwarpal.Accounts.authenticate("alice@example.com", "wrong password!",
                 ip: "203.0.113.5"
               )
    end

    test "gives every owned row to the right new owner", %{ids: ids} do
      owners = fn table ->
        %{rows: rows} =
          Repo.query!("""
          SELECT u.email, count(*) FROM #{table} t JOIN dwarpal_users u ON u.id = t.user_id GROUP BY 1 ORDER BY 1
          """)

        Map.new(rows, fn [email, n] -> {email, n} end)
      end

      assert owners.("businesses") == %{"alice@example.com" => 2, "bob@example.com" => 1}
      assert owners.("documents") == %{"alice@example.com" => 3, "bob@example.com" => 1}
      assert owners.("signatures") == %{"alice@example.com" => 1, "bob@example.com" => 1}
      assert owners.("stamps") == %{"alice@example.com" => 1, "bob@example.com" => 1}

      assert owners.("saved_entries") == %{
               "alice@example.com" => 2,
               "bob@example.com" => 1,
               "dan@example.com" => 1
             }

      assert owners.("contact_messages") == %{"alice@example.com" => 1, "carol@example.com" => 1}

      # The rows with no user have still none.
      assert scalar("SELECT count(*) FROM businesses WHERE user_id IS NULL") == 1
      assert scalar("SELECT count(*) FROM contact_messages WHERE user_id IS NULL") == 1
      assert Cutover.user_map()[ids.erin] == new_id("erin@example.com")

      assert scalar(
               "SELECT count(*) FROM documents d JOIN dwarpal_users u ON u.id = d.user_id WHERE u.email = 'erin@example.com'"
             ) == 0
    end

    test "keeps the links between rows (a document still has its business and signature)" do
      assert scalar("""
             SELECT count(*) FROM documents d
             JOIN businesses b ON b.id = d.business_id AND b.user_id = d.user_id
             JOIN signatures s ON s.id = d.signature_id AND s.user_id = d.user_id
             """) == 4
    end

    test "rewrites the three paths to the new folder" do
      alice = new_id("alice@example.com")
      bob = new_id("bob@example.com")

      assert scalar("SELECT path FROM signatures WHERE user_id = $1::text::uuid", [alice]) ==
               "#{alice}/aaaaaaaaaaaaaaaa.png"

      assert scalar("SELECT path FROM stamps WHERE user_id = $1::text::uuid", [bob]) ==
               "#{bob}/dddddddddddddddd.jpg"

      assert scalar(
               "SELECT logo_path FROM businesses WHERE user_id = $1::text::uuid AND logo_path IS NOT NULL",
               [bob]
             ) == "#{bob}/ffffffffffffffff.png"

      assert scalar("SELECT count(*) FROM businesses WHERE logo_path IS NULL") == 2
    end

    test "makes user_id a uuid again with the same constraint names, and the same on_delete" do
      for table <- @owned do
        assert scalar(
                 "SELECT data_type FROM information_schema.columns WHERE table_schema = current_schema() AND table_name = $1 AND column_name = 'user_id'",
                 [table]
               ) == "uuid"

        refute scalar(
                 "SELECT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = current_schema() AND table_name = $1 AND column_name = 'user_uuid')",
                 [table]
               )
      end

      %{rows: constraints} =
        Repo.query!("""
        SELECT conname, confrelid::regclass::text, confdeltype::text
        FROM pg_constraint
        WHERE connamespace = current_schema()::regnamespace AND conname LIKE '%\\_user_id\\_fkey' AND confrelid::regclass::text = 'dwarpal_users'
        ORDER BY 1
        """)

      assert constraints == [
               ["businesses_user_id_fkey", "dwarpal_users", "c"],
               ["contact_messages_user_id_fkey", "dwarpal_users", "n"],
               ["documents_user_id_fkey", "dwarpal_users", "c"],
               ["saved_entries_user_id_fkey", "dwarpal_users", "c"],
               ["signatures_user_id_fkey", "dwarpal_users", "c"],
               ["stamps_user_id_fkey", "dwarpal_users", "c"]
             ]
    end

    test "keeps nullable columns nullable and the others not" do
      nullable = fn table ->
        scalar(
          "SELECT is_nullable FROM information_schema.columns WHERE table_schema = current_schema() AND table_name = $1 AND column_name = 'user_id'",
          [table]
        )
      end

      assert nullable.("businesses") == "YES"
      assert nullable.("contact_messages") == "YES"

      for table <- ~w(documents signatures stamps saved_entries),
          do: assert(nullable.(table) == "NO")
    end

    test "makes the unique indexes again, with their names, and they hold" do
      %{rows: indexes} =
        Repo.query!("""
        SELECT indexname, indexdef LIKE 'CREATE UNIQUE%' FROM pg_indexes
        WHERE schemaname = current_schema() AND indexname IN (
          'signatures_user_id_lower_name_index', 'stamps_user_id_lower_name_index', 'saved_entries_user_id_key_lower_name_index',
          'businesses_user_id_index', 'documents_user_id_inserted_at_index', 'contact_messages_user_id_index')
        ORDER BY 1
        """)

      assert indexes == [
               ["businesses_user_id_index", false],
               ["contact_messages_user_id_index", false],
               ["documents_user_id_inserted_at_index", false],
               ["saved_entries_user_id_key_lower_name_index", true],
               ["signatures_user_id_lower_name_index", true],
               ["stamps_user_id_lower_name_index", true]
             ]

      alice = new_id("alice@example.com")
      bob = new_id("bob@example.com")

      insert = fn user, name ->
        Repo.query(
          "INSERT INTO signatures (user_id, name, path, inserted_at, updated_at) VALUES ($1::text::uuid, $2, 'x/y.png', now(), now())",
          [user, name]
        )
      end

      # The same name, in other letters, is the same name for one person, and a different person may use it.

      assert {:error, %Postgrex.Error{postgres: %{code: :unique_violation}}} =
               insert.(alice, "ALICE")

      assert {:ok, _} = insert.(bob, "Another one")
    end

    test "deleting a user in Dwarpal's table does what the old keys did" do
      alice = new_id("alice@example.com")
      Repo.query!("DELETE FROM dwarpal_users WHERE id = $1::text::uuid", [alice])

      # The rows she owned go, the message stays and loses its user.
      assert scalar("SELECT count(*) FROM documents") == 1
      assert scalar("SELECT count(*) FROM businesses WHERE name = 'Sunrise Fuel'") == 1
      assert scalar("SELECT count(*) FROM contact_messages") == 3
      assert scalar("SELECT count(*) FROM contact_messages WHERE user_id IS NULL") == 2
    end

    test "renames the old user tables and keeps them" do
      names = table_names()
      assert "legacy_users" in names
      assert "legacy_users_tokens" in names
      refute "users" in names
      refute "users_tokens" in names
      assert "cutover_user_map" in names

      assert scalar("SELECT count(*) FROM legacy_users") == 6
      assert scalar("SELECT count(*) FROM legacy_users_tokens") == 1
    end

    test "a second run changes nothing and says so" do
      before = scalar("SELECT count(*) FROM dwarpal_users")
      map = Cutover.user_map()

      assert %{changed: false, state: :done} = run!(false)
      assert %{changed: false, state: :done, dry_run: true} = run!(true)

      assert scalar("SELECT count(*) FROM dwarpal_users") == before
      assert Cutover.user_map() == map
      assert Cutover.report().state == :done
    end
  end

  describe "when a check fails" do
    # The cutover is one transaction: whatever fails, the old schema is as it was and nothing is in Dwarpal's tables.
    defp assert_untouched(before) do
      assert snapshot() == before
      assert scalar("SELECT count(*) FROM dwarpal_users") == 0
      assert scalar("SELECT count(*) FROM dwarpal_identities") == 0
      assert Cutover.user_map() == %{}
    end

    test "a path of another folder stops it, and everything is rolled back" do
      Repo.query!("UPDATE stamps SET path = '777/zzzzzzzzzzzzzzzz.png' WHERE path LIKE '%dddd%'")
      before = snapshot()

      assert_raise RuntimeError, ~r/cutover stopped.*paths_without_owner/, fn ->
        Cutover.run(dry_run: false)
      end

      assert_untouched(before)
    end

    test "an address Dwarpal refuses stops it, and everything is rolled back" do
      Repo.query!(
        "INSERT INTO users (email, inserted_at, updated_at) VALUES ('not-an-address', now(), now())"
      )

      before = snapshot()

      assert_raise RuntimeError, ~r/cutover stopped.*import_refusals/, fn ->
        Cutover.run(dry_run: false)
      end

      assert_untouched(before)
    end

    test "a failure after the first tables were changed rolls those back too" do
      # Stamps are changed after businesses and documents and signatures: break the last step of the run for them.
      Repo.query!("ALTER TABLE stamps ADD COLUMN user_uuid text")
      before = snapshot()

      assert_raise Postgrex.Error, fn -> Cutover.run(dry_run: false) end
      assert_untouched(before)
    end

    test "dwarpal_users that is not empty stops it: the import would skip people" do
      Repo.query!(
        "INSERT INTO dwarpal_users (id, email, locale, time_zone, inserted_at, updated_at) VALUES (gen_random_uuid(), 'someone@example.com', 'en-in', 'Etc/UTC', now(), now())"
      )

      before = snapshot()

      assert_raise RuntimeError, ~r/dwarpal_users is not empty/, fn ->
        Cutover.run(dry_run: false)
      end

      assert snapshot() == before
      assert scalar("SELECT count(*) FROM dwarpal_users") == 1
    end

    test "the dry run is not a way round the checks" do
      Repo.query!("UPDATE stamps SET path = '777/zzzzzzzzzzzzzzzz.png' WHERE path LIKE '%dddd%'")
      assert_raise RuntimeError, ~r/cutover stopped/, fn -> Cutover.run(dry_run: true) end
    end
  end

  test "run/1 needs dry_run to be said: it is never a default" do
    assert_raise KeyError, fn -> Cutover.run([]) end
  end

  describe "rename_uploads/2" do
    setup %{ids: ids} do
      run!(false)
      %{map: Cutover.user_map(), ids: ids}
    end

    test "moves the folder of every user who has files, and nothing else", %{
      root: root,
      map: map,
      ids: ids
    } do
      result = Cutover.rename_uploads(map, dry_run: false)

      assert Enum.sort(result.moved) == Enum.sort([to_string(ids.alice), to_string(ids.bob)])
      assert result.conflicts == []
      assert result.failed == []

      assert File.regular?(Path.join([root, map[ids.alice], "aaaaaaaaaaaaaaaa.png"]))
      assert File.regular?(Path.join([root, map[ids.bob], "ffffffffffffffff.png"]))
      refute File.exists?(Path.join(root, to_string(ids.alice)))
      assert length(result.nothing_to_move) == 4
    end

    test "every file that a row names is where the row says, after the move", %{map: map} do
      Cutover.rename_uploads(map, dry_run: false)

      for {table, column} <- [
            {"signatures", "path"},
            {"stamps", "path"},
            {"businesses", "logo_path"}
          ] do
        %{rows: rows} = Repo.query!("SELECT #{column} FROM #{table} WHERE #{column} IS NOT NULL")
        assert rows != []

        for [path] <- rows,
            do: assert(File.regular?(QuickSlips.Uploads.path(path)), "#{path} is missing")
      end
    end

    test "a dry run lists what it would move and moves nothing", %{root: root, map: map, ids: ids} do
      result = Cutover.rename_uploads(map, dry_run: true)

      assert result.dry_run
      assert Enum.sort(result.would_move) == Enum.sort([to_string(ids.alice), to_string(ids.bob)])
      assert result.moved == []
      assert File.dir?(Path.join(root, to_string(ids.alice)))
    end

    test "is safe to run again: a folder that is moved is skipped", %{map: map, ids: ids} do
      Cutover.rename_uploads(map, dry_run: false)
      second = Cutover.rename_uploads(map, dry_run: false)

      assert second.moved == []

      assert Enum.sort(second.already_moved) ==
               Enum.sort([to_string(ids.alice), to_string(ids.bob)])

      assert second.conflicts == []
    end

    test "when both folders exist it is a conflict, and nothing is moved, overwritten or deleted",
         %{root: root, map: map, ids: ids} do
      File.mkdir_p!(Path.join(root, map[ids.alice]))
      File.write!(Path.join([root, map[ids.alice], "other.png"]), "the other folder")

      result = Cutover.rename_uploads(map, dry_run: false)

      assert result.conflicts == [to_string(ids.alice)]
      assert result.moved == [to_string(ids.bob)]
      assert File.read!(Path.join([root, map[ids.alice], "other.png"])) == "the other folder"
      assert File.regular?(Path.join([root, to_string(ids.alice), "aaaaaaaaaaaaaaaa.png"]))
      refute File.exists?(Path.join([root, map[ids.alice], "aaaaaaaaaaaaaaaa.png"]))
    end

    test "format/1 says what happened", %{map: map} do
      assert map |> Cutover.rename_uploads(dry_run: true) |> Cutover.format() =~
               "DRY RUN, nothing moved"
    end

    test "takes the folder from the options, for a copy of the uploads somewhere else", %{
      map: map
    } do
      other =
        Path.join(
          System.tmp_dir!(),
          "quickslips-cutover-other-#{System.unique_integer([:positive])}"
        )

      on_exit(fn -> File.rm_rf(other) end)
      File.mkdir_p!(Path.join(other, "1"))

      result =
        Cutover.rename_uploads(Map.put(map, 1, Ecto.UUID.generate()), dry_run: true, root: other)

      assert result.would_move == ["1"]
    end
  end

  describe "format/1 of a run" do
    test "tells a person what the dry run did" do
      {:ok, result} = Cutover.run(dry_run: true)
      text = Cutover.format(result)

      assert text =~ "DRY RUN (rolled back, nothing changed)"
      assert text =~ "Users imported: 6"
      assert text =~ "signatures: 2 rows"
    end
  end
end
