defmodule QuickSlips.Auth do
  @moduledoc """
  What the rest of the site may ask of the scope of a request: is somebody signed in, who, and which id owns the rows.

  The scope (`current_scope`) is `nil` for a visitor who is not signed in, and a `QuickSlips.Accounts.Scope` with the
  user otherwise. Nothing outside this module should depend on that: not `if @current_scope`, not `scope && scope.user`,
  not `scope.user.id`, not a `%Scope{}` in a function head. A scope for an anonymous visitor may later be a struct whose
  user is `nil` (which is truthy), and then every one of those checks would be wrong, while a call to the functions
  here keeps its meaning. So this is the one place that knows how a scope is built and read.

    * `signed_in?/1`: whether the scope has a user;
    * `user/1`: the user, or `nil`;
    * `user_id/1`: the id of the user, or `nil`;
    * `user_id!/1`: the id of the user, and it raises when nobody is signed in. Contexts use it for the owner of the rows
      they read and write, so that an anonymous visitor can never reach them (it fails instead of matching `nil`);
    * `scope_for/1`: the scope of a user (`nil` gives the scope of an anonymous visitor).
  """

  alias QuickSlips.Accounts.Scope

  @doc "Whether somebody is signed in. `nil` (an anonymous visitor) is not."
  def signed_in?(%{user: %{}}), do: true
  def signed_in?(_scope), do: false

  @doc "The signed-in user of the scope, or `nil`."
  def user(%{user: %{} = user}), do: user
  def user(_scope), do: nil

  @doc "The id of the signed-in user, or `nil`."
  def user_id(scope) do
    case user(scope) do
      %{id: id} -> id
      nil -> nil
    end
  end

  @doc "The id of the signed-in user. Raises `ArgumentError` when nobody is signed in."
  def user_id!(scope) do
    case user_id(scope) do
      nil -> raise ArgumentError, "expected a scope with a signed-in user, got: #{inspect(scope)}"
      id -> id
    end
  end

  @doc "The scope of `user`; `nil` gives the scope of a visitor who is not signed in."
  def scope_for(user), do: Scope.for_user(user)
end
