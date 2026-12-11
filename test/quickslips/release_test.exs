defmodule QuickSlips.ReleaseTest do
  # Not async: the list of admins is a setting of the whole application, and the uploads folder is shared.
  use QuickSlips.DataCase, async: false

  import ExUnit.CaptureIO
  import QuickSlips.AccountsFixtures
  import QuickSlips.SiteHelpers

  alias QuickSlips.{Auth, AuthTestHelpers, Release, Uploads}

  describe "grant_admins/0" do
    test "gives the admin role to the confirmed accounts of ADMIN_EMAILS, and says what it did" do
      admin = user_fixture()
      unconfirmed = unconfirmed_user_fixture()
      nobody = unique_user_email()
      other = user_fixture()

      put_setting(:admin_emails, [admin.email, unconfirmed.email, nobody])

      output = capture_io(fn -> assert Release.grant_admins() == :ok end)

      assert output =~ "admin #{admin.email}: granted"
      assert output =~ "admin #{unconfirmed.email}: unconfirmed"
      assert output =~ "admin #{nobody}: no_account"
      assert Auth.admin?(AuthTestHelpers.scope_for(admin))
      refute Auth.admin?(AuthTestHelpers.scope_for(unconfirmed))
      refute Auth.admin?(AuthTestHelpers.scope_for(other))
    end

    test "is safe to run again" do
      admin = user_fixture()
      put_setting(:admin_emails, [admin.email])

      capture_io(fn -> Release.grant_admins() end)
      output = capture_io(fn -> Release.grant_admins() end)

      assert output =~ "admin #{admin.email}: already"
    end

    test "with no list does nothing" do
      put_setting(:admin_emails, [])

      assert capture_io(fn -> assert Release.grant_admins() == :ok end) == ""
    end
  end

  describe "cutover_finish/0" do
    setup do
      root =
        Path.join(
          System.tmp_dir!(),
          "quickslips-release-test-#{System.unique_integer([:positive])}"
        )

      File.mkdir_p!(root)
      put_setting(:uploads_dir, root)
      on_exit(fn -> File.rm_rf!(root) end)
      %{root: root}
    end

    test "does nothing when the cutover left no map (a database that never had the old ids)" do
      assert capture_io(fn -> assert Release.cutover_finish() == :ok end) == ""
    end

    test "renames the folder of an old id to the new id, and leaves nothing behind", %{root: root} do
      new_id = Ecto.UUID.generate()
      File.mkdir_p!(Path.join(root, "42"))
      File.write!(Path.join([root, "42", "a.png"]), "picture")

      Repo.query!("INSERT INTO cutover_user_map (old_id, new_id) VALUES (42, $1)", [
        Ecto.UUID.dump!(new_id)
      ])

      capture_io(fn -> assert Release.cutover_finish() == :ok end)

      refute File.exists?(Path.join(root, "42"))
      assert File.read!(Path.join([root, new_id, "a.png"])) == "picture"
      assert Uploads.path("#{new_id}/a.png") == Path.join([root, new_id, "a.png"])
    end

    test "is safe to run again", %{root: root} do
      new_id = Ecto.UUID.generate()
      File.mkdir_p!(Path.join(root, "43"))

      Repo.query!("INSERT INTO cutover_user_map (old_id, new_id) VALUES (43, $1)", [
        Ecto.UUID.dump!(new_id)
      ])

      capture_io(fn -> Release.cutover_finish() end)
      capture_io(fn -> assert Release.cutover_finish() == :ok end)

      assert File.dir?(Path.join(root, new_id))
    end

    test "never overwrites: a folder whose new name is taken is left alone", %{root: root} do
      new_id = Ecto.UUID.generate()
      File.mkdir_p!(Path.join(root, "44"))
      File.mkdir_p!(Path.join(root, new_id))

      Repo.query!("INSERT INTO cutover_user_map (old_id, new_id) VALUES (44, $1)", [
        Ecto.UUID.dump!(new_id)
      ])

      capture_io(fn -> assert Release.cutover_finish() == :ok end)

      assert File.dir?(Path.join(root, "44"))
      assert File.dir?(Path.join(root, new_id))
    end
  end
end
