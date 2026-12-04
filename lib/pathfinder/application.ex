defmodule Pathfinder.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    Pathfinder.SkillGraph.load!()

    children = [
      PathfinderWeb.Telemetry,
      Pathfinder.Repo,
      {Ecto.Migrator,
       repos: Application.fetch_env!(:pathfinder, :ecto_repos), skip: skip_migrations?()},
      {DNSCluster, query: Application.get_env(:pathfinder, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Pathfinder.PubSub},
      {Task.Supervisor, name: Pathfinder.TaskSupervisor},
      Pathfinder.Agent.CircuitBreaker,
      # Start a worker by calling: Pathfinder.Worker.start_link(arg)
      # {Pathfinder.Worker, arg},
      # Start to serve requests, typically the last entry
      PathfinderWeb.Endpoint
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Pathfinder.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    PathfinderWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  defp skip_migrations?() do
    # By default, sqlite migrations are run when using a release
    System.get_env("RELEASE_NAME") == nil
  end
end
