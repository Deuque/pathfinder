# A demo profile: a mobile developer aiming for a backend role.
#
#     mix run priv/repo/seeds.exs

alias Pathfinder.{Profiles, SkillGraph}

skill_id = fn name ->
  case Enum.find(SkillGraph.search(name), &(&1.name == name)) do
    nil -> raise "seed skill #{inspect(name)} is not in priv/skills.json"
    skill -> skill.id
  end
end

if Enum.any?(Profiles.list_profiles(), &(&1.name == "Sam (demo)")) do
  IO.puts("Demo profile already exists.")
else
  {:ok, profile} = Profiles.create_profile(%{name: "Sam (demo)"})

  profile =
    Enum.reduce(
      [
        {"Dart", 4, 5},
        {"Flutter", 4, 4},
        {"Firebase", 3, 3},
        {"Git", 4, 6},
        {"SQL", 3, 3},
        {"MySQL", 3, 2},
        {"REST API", 3, 4},
        {"JavaScript", 2, 2}
      ],
      profile,
      fn {name, level, years}, profile ->
        {:ok, profile} =
          Profiles.put_skill(profile, %{skill_id: skill_id.(name), level: level, years: years})

        profile
      end
    )

  {:ok, _profile} =
    Profiles.set_goal(profile, %{
      goal_kind: :role,
      goal_text: "Backend engineer at a fintech",
      goal_target_ids:
        Enum.map(
          ["Spring Boot", "PostgreSQL", "Docker", "Kubernetes", "Redis", "Microservices"],
          skill_id
        )
    })

  IO.puts("Created the demo profile.")
end
