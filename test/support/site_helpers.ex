defmodule QuickSlips.SiteHelpers do
  @moduledoc """
  For tests that depend on a setting of the site. The settings belong to the whole application, so a test module
  that uses these must not be `async`. Each one is put back when the test ends.
  """
  import ExUnit.Callbacks, only: [on_exit: 1]

  @doc "Sets the contact address (`nil` for none)."
  def put_contact_email(email), do: put_setting(:contact_email, email)

  @doc "Sets the daily ceilings of the contact form, like `[user: 2, all: 5, to: 2]`."
  def put_contact_limits(limits), do: put_setting(:contact_limits, limits)

  @doc """
  Says which addresses are admins (`ADMIN_EMAILS`): the list of lower-case addresses. As at a start of the site, the
  confirmed accounts among them are given the admin role (`QuickSlips.Admins.grant/1`, which is what
  `QuickSlips.Release.grant_admins/0` runs), so call it after the users are made. An address that is not in the list is
  not made an admin, and one that was is not stripped of the role (as in production).
  """
  def put_admin_emails(emails) do
    put_setting(:admin_emails, emails)
    QuickSlips.Admins.grant(emails)
    :ok
  end

  @doc """
  Switches sign-in with a provider (`:google` or `:microsoft`) on or off, as `config/runtime.exs` does by whether the
  keys are set. The tests have both on, answered by Dwarpal's fake strategy.
  """
  def put_provider_enabled(provider, enabled?) when provider in [:google, :microsoft] do
    env = Application.get_all_env(:dwarpal)
    on_exit(fn -> Dwarpal.Config.load!() end)

    sign_in =
      Keyword.update!(
        Dwarpal.Config.get(:sign_in),
        provider,
        &Keyword.put(&1, :enabled, enabled?)
      )

    Dwarpal.Config.load!(Keyword.put(env, :sign_in, sign_in))
  end

  @doc """
  Changes a key of Dwarpal's configuration for the rest of the test: `put_dwarpal(:rate_limits, reset_password: {1, :minute})`
  or `put_dwarpal(:lockout, max_attempts: 2)`. The keys given are merged into the ones the application has.
  """
  def put_dwarpal(key, overrides) when is_atom(key) and is_list(overrides) do
    previous = Application.fetch_env(:dwarpal, key)
    current = Application.get_env(:dwarpal, key, [])
    Application.put_env(:dwarpal, key, Keyword.merge(current, overrides))
    Dwarpal.Config.load!()

    on_exit(fn ->
      case previous do
        {:ok, old} -> Application.put_env(:dwarpal, key, old)
        :error -> Application.delete_env(:dwarpal, key)
      end

      Dwarpal.Config.load!()
    end)
  end

  def put_setting(key, value), do: put_env(:quickslips, key, value)

  defp put_env(app, key, value) do
    previous = Application.fetch_env(app, key)
    Application.put_env(app, key, value)

    on_exit(fn ->
      case previous do
        {:ok, old} -> Application.put_env(app, key, old)
        :error -> Application.delete_env(app, key)
      end
    end)
  end
end
