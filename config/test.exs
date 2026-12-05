import Config

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :pathfinder, Pathfinder.Repo,
  database: Path.expand("../pathfinder_test.db", __DIR__),
  pool_size: 5,
  pool: Ecto.Adapters.SQL.Sandbox

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :pathfinder, PathfinderWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "4tfccP+2rEDwycuWQ3ev8jMd1vidJPpIvKjVVBlqDvyERvphF7kLurCsgJt9yD/X",
  server: false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

config :pathfinder, Pathfinder.Agent, adapter: Pathfinder.LLM.Mock, timeout: 100

config :pathfinder, Pathfinder.LLM.Anthropic,
  api_key: "test-not-a-real-key",
  req_options: [plug: {Req.Test, Pathfinder.LLM.Anthropic}]

config :pathfinder, Pathfinder.LLM.Ollama, req_options: [plug: {Req.Test, Pathfinder.LLM.Ollama}]

config :pathfinder, Pathfinder.LLM.Gemini,
  api_key: "test-not-a-real-key",
  req_options: [plug: {Req.Test, Pathfinder.LLM.Gemini}]

config :pathfinder, Pathfinder.GitHub, req_options: [plug: {Req.Test, Pathfinder.GitHub}]
