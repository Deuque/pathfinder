defmodule Pathfinder.ProfilesTest do
  use Pathfinder.DataCase

  alias Pathfinder.Profiles

  setup do
    {:ok, profile} = Profiles.create_profile(%{name: "Ada"})
    %{profile: profile}
  end

  test "a profile needs a name" do
    assert {:error, changeset} = Profiles.create_profile(%{name: ""})
    assert "can't be blank" in errors_on(changeset).name
  end

  describe "goal" do
    test "stores kind, free text and target skills", %{profile: profile} do
      assert {:ok, profile} =
               Profiles.set_goal(profile, %{
                 goal_kind: :role,
                 goal_text: "backend role at a fintech",
                 goal_target_ids: [80, 14]
               })

      assert %{goal_kind: :role, goal_target_ids: [80, 14]} = Profiles.get_profile!(profile.id)
    end

    test "rejects targets that are not in the skill graph", %{profile: profile} do
      assert {:error, changeset} =
               Profiles.set_goal(profile, %{goal_kind: :stack, goal_target_ids: [80, 999_999]})

      assert ["contains unknown skills: 999999"] = errors_on(changeset).goal_target_ids
    end

    test "needs at least one target", %{profile: profile} do
      assert {:error, changeset} =
               Profiles.set_goal(profile, %{goal_kind: :stack, goal_target_ids: []})

      assert errors_on(changeset).goal_target_ids == ["pick at least one target skill"]
    end
  end

  describe "skills" do
    test "putting the same skill again updates it instead of duplicating", %{profile: profile} do
      {:ok, _} = Profiles.put_skill(profile, %{skill_id: 7, level: 2, years: 1})
      {:ok, profile} = Profiles.put_skill(profile, %{skill_id: 7, level: 4, years: 3})

      assert [%{skill_id: 7, level: 4, years: 3}] = profile.skills
    end

    test "rejects levels outside 1..5 and unknown skills", %{profile: profile} do
      assert {:error, cs} = Profiles.put_skill(profile, %{skill_id: 7, level: 6})
      assert errors_on(cs).level != []

      assert {:error, cs} = Profiles.put_skill(profile, %{skill_id: 999_999, level: 3})
      assert errors_on(cs).skill_id == ["contains unknown skills: 999999"]
    end

    test "can be removed", %{profile: profile} do
      {:ok, profile} = Profiles.put_skill(profile, %{skill_id: 7, level: 3})
      assert Profiles.remove_skill(profile, 7).skills == []
    end
  end

  test "a gap override can be flipped and cleared", %{profile: profile} do
    {:ok, _} = Profiles.put_override(profile, 13, :add)
    {:ok, profile} = Profiles.put_override(profile, 13, :remove)
    assert [%{skill_id: 13, action: :remove}] = profile.gap_overrides

    assert Profiles.clear_override(profile, 13).gap_overrides == []
  end
end
