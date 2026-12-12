defmodule QuickSlips.AdminsTest do
  use QuickSlips.DataCase, async: true

  import QuickSlips.AccountsFixtures

  alias QuickSlips.{Admins, Auth, AuthTestHelpers}

  describe "grant/1" do
    test "gives the role to a confirmed account, and the scope then has the admin permission" do
      user = user_fixture()
      refute Auth.admin?(AuthTestHelpers.scope_for(user))

      assert Admins.grant([user.email]) == [{user.email, :granted}]

      assert Auth.admin?(AuthTestHelpers.scope_for(user))
      assert Admins.role() in Dwarpal.Accounts.get_user!(user.id).platform_roles
    end

    test "is safe to repeat" do
      user = user_fixture()

      assert Admins.grant([user.email]) == [{user.email, :granted}]
      assert Admins.grant([user.email]) == [{user.email, :already}]
    end

    test "gives nothing to an account that was never confirmed: anyone can register an address that is not theirs" do
      user = unconfirmed_user_fixture()

      assert Admins.grant([user.email]) == [{user.email, :unconfirmed}]
      refute Auth.admin?(AuthTestHelpers.scope_for(user))
    end

    test "reports an address with no account, and gives the role once it has one" do
      email = unique_user_email()
      assert Admins.grant([email]) == [{email, :no_account}]

      user = user_fixture(%{email: email})
      assert Admins.grant([email]) == [{email, :granted}]
      assert Auth.admin?(AuthTestHelpers.scope_for(user))
    end

    test "does the addresses of the list one by one" do
      one = user_fixture()
      two = unconfirmed_user_fixture()

      assert Admins.grant([one.email, two.email]) ==
               [{one.email, :granted}, {two.email, :unconfirmed}]
    end

    test "an address that is not in the list is not made an admin" do
      listed = user_fixture()
      other = user_fixture()

      Admins.grant([listed.email])

      refute Auth.admin?(AuthTestHelpers.scope_for(other))
    end
  end

  describe "who is an admin" do
    test "a visitor who is not signed in is not" do
      refute Auth.admin?(Auth.scope_for(nil))
      refute Auth.admin?(nil)
    end

    test "a user without the role is not, a user with it is" do
      user = user_fixture()
      refute Auth.admin?(AuthTestHelpers.scope_for(user))

      {:ok, _} = Dwarpal.Platform.grant(user, Admins.role())

      assert Auth.admin?(AuthTestHelpers.scope_for(user))
    end

    test "the support role does not open the admin pages" do
      user = user_fixture()
      {:ok, _} = Dwarpal.Platform.grant(user, "support")

      refute Auth.admin?(AuthTestHelpers.scope_for(user))
    end

    test "taking the role away takes the admin pages away" do
      user = user_fixture()
      {:ok, user} = Dwarpal.Platform.grant(user, Admins.role())
      assert Auth.admin?(AuthTestHelpers.scope_for(user))

      {:ok, _} = Dwarpal.Platform.revoke(user, Admins.role())

      refute Auth.admin?(AuthTestHelpers.scope_for(user))
    end
  end
end
