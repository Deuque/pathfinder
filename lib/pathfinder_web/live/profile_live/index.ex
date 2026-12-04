defmodule PathfinderWeb.ProfileLive.Index do
  use PathfinderWeb, :live_view

  alias Pathfinder.Profiles
  alias Pathfinder.Profiles.Profile

  @impl true
  def mount(_params, _session, socket) do
    profiles = Profiles.list_profiles()

    {:ok,
     socket
     |> assign(page_title: "Your learning path, mapped", profile_count: length(profiles))
     |> assign(form: to_form(Profiles.change_profile(%Profile{})))
     |> stream(:profiles, profiles)}
  end

  @impl true
  def handle_event("validate", %{"profile" => params}, socket) do
    changeset = Profiles.change_profile(%Profile{}, params)
    {:noreply, assign(socket, form: to_form(changeset, action: :validate))}
  end

  def handle_event("create", %{"profile" => params}, socket) do
    case Profiles.create_profile(params) do
      {:ok, profile} -> {:noreply, push_navigate(socket, to: ~p"/profiles/#{profile}")}
      {:error, changeset} -> {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="mx-auto max-w-3xl space-y-10 py-6">
        <div class="space-y-3 text-center">
          <h1 class="text-4xl font-bold tracking-tight sm:text-5xl">
            Your skills. Your goal. <span class="text-[#c62828]">The path between.</span>
          </h1>
          <p class="text-lg text-base-content/70">
            Tell Pathfinder what you know and where you want to go. It finds the gaps,
            orders them, and pins your route on a map you can work through, 20 minutes at a time.
          </p>
        </div>

        <.form
          for={@form}
          id="profile-form"
          phx-change="validate"
          phx-submit="create"
          class="mx-auto flex max-w-md items-start gap-2"
        >
          <div class="flex-1">
            <.input field={@form[:name]} placeholder="Your name" autocomplete="off" />
          </div>
          <button id="create-profile" class="btn btn-primary mt-1">Start</button>
        </.form>

        <div :if={@profile_count > 0} class="space-y-3">
          <h2 class="text-sm font-semibold uppercase tracking-wide text-base-content/60">
            Pick up where you left off
          </h2>
          <ul id="profiles" phx-update="stream" class="grid gap-3 sm:grid-cols-2">
            <li :for={{dom_id, profile} <- @streams.profiles} id={dom_id}>
              <.link
                navigate={~p"/profiles/#{profile}"}
                class="flex items-center justify-between rounded-xl border border-base-300 bg-base-100 p-4 transition hover:border-primary hover:shadow"
              >
                <span>
                  <span class="block font-semibold">{profile.name}</span>
                  <span class="block text-sm text-base-content/60">
                    {profile.goal_text || "No goal yet"}
                  </span>
                </span>
                <.icon name="hero-arrow-right" class="size-4 text-base-content/50" />
              </.link>
            </li>
          </ul>
        </div>
      </div>
    </Layouts.app>
    """
  end
end
