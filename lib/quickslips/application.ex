defmodule QuickSlips.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    # Once a day: the old events of the audit log are deleted (not in the tests, see config/test.exs).
    children =
      [
        QuickSlipsWeb.Telemetry,
        QuickSlips.Repo,
        QuickSlips.Templates.Registry,
        {DNSCluster, query: Application.get_env(:quickslips, :dns_cluster_query) || :ignore},
        {Phoenix.PubSub, name: QuickSlips.PubSub},
        # For work that should not hold a visitor up, like the e-mails that follow a message of the contact form.
        {Task.Supervisor, name: QuickSlips.TaskSupervisor},
        # The counters that say "slow down" (bursts of requests, wrong passwords, e-mails): in memory, for minutes.
        QuickSlips.RateLimit
      ] ++
        QuickSlips.AuditPruner.children() ++
        [
          # Start to serve requests, typically the last entry
          QuickSlipsWeb.Endpoint
        ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: QuickSlips.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    QuickSlipsWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
