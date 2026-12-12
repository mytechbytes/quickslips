defmodule QuickSlipsWeb.AdminAuth do
  @moduledoc """
  The guard of the admin pages (`/admin/errors`, `/admin/messages`): the people with the platform role of an admin
  (`QuickSlips.Auth.admin?/1`; the role comes from `ADMIN_EMAILS`, see `QuickSlips.Admins`).

    * `require_admin/2` is the plug of the routes: everybody else, signed in or not, gets a 404 as if the page did not
      exist. It is used after `:require_authenticated_user` or alone, with the same answer.
    * `on_mount(:require_admin)` is the hook of the LiveViews, for a live navigation (which does not run the plugs):
      everybody else is sent to the home page.
  """
  use QuickSlipsWeb, :verified_routes

  alias QuickSlips.Auth

  @doc "Plug for routes that only admins may open. Everybody else gets a 404."
  def require_admin(conn, _opts) do
    if Auth.admin?(conn.assigns[:current_scope]) do
      conn
    else
      raise QuickSlipsWeb.NotFoundError
    end
  end

  @doc """
  `on_mount` for LiveViews that only admins may open. It reads the scope itself, so it also works outside the site's
  live session (the error dashboard).
  """
  def on_mount(:require_admin, params, session, socket) do
    {:cont, socket} =
      Dwarpal.Auth.LiveHooks.on_mount(:mount_current_scope, params, session, socket)

    if Auth.admin?(socket.assigns.current_scope) do
      {:cont, socket}
    else
      {:halt, Phoenix.LiveView.redirect(socket, to: ~p"/")}
    end
  end
end
