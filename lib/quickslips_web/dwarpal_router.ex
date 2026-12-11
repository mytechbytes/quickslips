defmodule QuickSlipsWeb.DwarpalRouter do
  @moduledoc """
  The routes of Dwarpal's screens on this site, written by hand from `dwarpal_routes(:none)` (the site has no
  workspaces). Two macros, because the site has ONE live session for every page (so that a click on a link is a live
  navigation wherever it goes, log-in included), and a router cannot split a macro's routes around it:

    * `dwarpal_routes/0`: what is not a LiveView (the provider sign-in, log in and out, the password and the address
      change of the settings page). Called at the top level of the router, in the order the router needs.
    * `dwarpal_live_routes/0`: the LiveViews (log in, sign up, the link in an e-mail, forgotten password, confirmation and its resend, settings, devices). Called
      inside `live_session :current_user`, whose hooks give them the scope (`Dwarpal.Auth.LiveHooks`) and the locale.

  Both go above `/:locale` and `/:locale/:slug`, which take any one or two segments. Needs `import Dwarpal.Auth` (the
  plugs `:require_authenticated_user` and `:redirect_if_user_is_authenticated`) in the router.
  """

  defmacro dwarpal_routes do
    quote do
      # The provider sign-in (Google, Microsoft). A provider that is not switched on is a 404 (the controller).
      scope "/", QuickSlipsWeb do
        pipe_through [:browser]

        get "/auth/:provider", UserOAuthController, :request
        get "/auth/:provider/callback", UserOAuthController, :callback

        post "/users/log-in", UserSessionController, :create
        delete "/users/log-out", UserSessionController, :delete
      end

      # Not LiveViews, and for a signed-in user: a plug sends the others to the log-in page.
      scope "/", QuickSlipsWeb do
        pipe_through [:browser, :require_authenticated_user]

        post "/users/settings/password", UserSettingsController, :update_password
        get "/users/settings/confirm-email/:token", UserSettingsController, :confirm_email
      end
    end
  end

  defmacro dwarpal_live_routes do
    quote do
      # People who are not signed in. A signed-in user who opens one of these is sent to the settings page: by the plug
      # on a first load, and by `on_mount {Dwarpal.Auth.LiveHooks, :redirect_if_authenticated}` of each LiveView on a
      # live navigation (which does not run the plugs again).
      scope "/" do
        pipe_through [:redirect_if_user_is_authenticated]

        live "/users/register", UserLive.Registration, :new
        live "/users/log-in", UserLive.Login, :new
        live "/users/log-in/:token", UserLive.MagicLink, :new
      end

      # Forgotten password, and the confirmation of an address: for anybody, signed in or not. A signed-in person may have
      # forgotten the password too (the settings page asks for it), and may be asking for the confirmation of their own
      # address, so these have no redirect.
      live "/users/reset-password", UserLive.ForgotPassword, :new
      live "/users/reset-password/:token", UserLive.ResetPassword, :edit
      live "/users/confirm", UserLive.ResendConfirmation, :new
      live "/users/confirm/:token", UserLive.Confirmation, :edit

      # The account.
      scope "/" do
        pipe_through [:require_authenticated_user]

        live "/users/settings", UserLive.Settings, :edit
        live "/users/sessions", UserLive.Sessions, :index
      end
    end
  end
end
