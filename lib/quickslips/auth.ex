defmodule QuickSlips.Auth do
  @moduledoc """
  What the rest of the site may ask of the scope of a request: is somebody signed in, who, which id owns the rows, and
  may they open the admin pages.

  The scope (`current_scope`) is a `Dwarpal.Scope`. A visitor who is not signed in has the scope of an anonymous
  visitor: a struct whose `user` is `nil`. So nothing outside this module may look at the scope itself: not `if
  @current_scope` (always true), not `scope && scope.user`, not `scope.user.id`, not a `%Scope{}` in a function head.
  A call to the functions here keeps its meaning whatever the scope is built from, and this is the one place that knows
  how it is built and read.

    * `signed_in?/1`: whether the scope has a user (`nil`, which older callers still pass, is nobody);
    * `user/1`: the user (a `Dwarpal.Accounts.User`), or `nil`;
    * `user_id/1`: the id of the user (a UUID string), or `nil`;
    * `user_id!/1`: the id of the user, and it raises when nobody is signed in. Contexts use it for the owner of the rows
      they read and write, so that an anonymous visitor can never reach them (it fails instead of matching `nil`);
    * `admin?/1`: whether the signed-in user may open the admin pages (a platform role, see below);
    * `scope_for/1`: the scope of a user (`nil` gives the scope of an anonymous visitor).

  ## Who is an admin

  The people in `ADMIN_EMAILS` get the platform role `platform_admin` of Dwarpal (`QuickSlips.Release.grant_admins/0`,
  which runs after every migration). The role holds every platform permission, and the admin pages ask for the one
  permission `"site:admin"`, which the other platform role of Dwarpal (`support`) does not have.
  """

  alias Dwarpal.Scope

  # The one permission the admin pages ask for. `platform_admin` holds all of them (`:all`); `support` holds two others.
  @admin_permission "site:admin"

  @doc "The platform permission of the admin pages."
  def admin_permission, do: @admin_permission

  # Anything with a `user:` is read the same way (a scope, or the map a context such as `QuickSlips.Contact` is given).
  @doc "Whether somebody is signed in. `nil` and the scope of an anonymous visitor are not."
  def signed_in?(%Scope{} = scope), do: Scope.signed_in?(scope)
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

  @doc "Whether the signed-in user holds the platform permission of the admin pages."
  def admin?(%Scope{} = scope), do: Dwarpal.platform_can?(scope, @admin_permission)
  def admin?(_scope), do: false

  @doc "The scope of `user`; `nil` gives the scope of a visitor who is not signed in."
  def scope_for(user), do: Scope.for_user(user)

  @doc """
  Signs the user out of every device but the one whose session token is `current_token` (the raw token of the session
  cookie). The pages those devices have open are closed. Returns how many were ended.
  """
  def revoke_other_sessions(user, current_token) do
    others =
      user |> Dwarpal.Accounts.list_user_sessions(current_token) |> Enum.reject(& &1.current?)

    revoked =
      for session <- others,
          {:ok, token} <- [Dwarpal.Accounts.revoke_user_session(user, session.id)],
          do: token

    Dwarpal.Auth.disconnect_sessions(revoked)
    length(revoked)
  end
end
