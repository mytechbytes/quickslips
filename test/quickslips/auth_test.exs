defmodule QuickSlips.AuthTest do
  use QuickSlips.DataCase, async: true

  import QuickSlips.AccountsFixtures

  alias QuickSlips.Auth

  describe "a visitor who is not signed in" do
    test "has no scope, no user and no id" do
      scope = Auth.scope_for(nil)

      refute Auth.signed_in?(scope)
      assert Auth.user(scope) == nil
      assert Auth.user_id(scope) == nil
    end

    test "is the same when no scope was assigned at all" do
      refute Auth.signed_in?(nil)
      assert Auth.user(nil) == nil
      assert Auth.user_id(nil) == nil
    end

    test "a scope whose user is nil counts as anonymous too" do
      scope = %{user: nil}

      refute Auth.signed_in?(scope)
      assert Auth.user(scope) == nil
      assert Auth.user_id(scope) == nil
    end

    test "user_id!/1 refuses it, so a context never works on the rows of nobody" do
      assert_raise ArgumentError, fn -> Auth.user_id!(nil) end
      assert_raise ArgumentError, fn -> Auth.user_id!(%{user: nil}) end
    end
  end

  describe "a signed-in user" do
    setup do
      user = user_fixture()
      %{user: user, scope: Auth.scope_for(user)}
    end

    test "is signed in and gives the user and the id", %{user: user, scope: scope} do
      assert Auth.signed_in?(scope)
      assert Auth.user(scope).id == user.id
      assert Auth.user_id(scope) == user.id
      assert Auth.user_id!(scope) == user.id
    end

    test "the scope of the fixtures is the scope of the site", %{user: user, scope: scope} do
      assert user_scope_fixture(user) == scope
      assert Auth.signed_in?(user_scope_fixture())
    end
  end

  describe "QuickSlips.AuthTestHelpers.owner_id/1" do
    test "reads the id of a user, of a scope and of nobody" do
      user = user_fixture()

      assert QuickSlips.AuthTestHelpers.owner_id(user) == user.id
      assert QuickSlips.AuthTestHelpers.owner_id(Auth.scope_for(user)) == user.id
      assert QuickSlips.AuthTestHelpers.owner_id(nil) == nil
    end
  end
end
