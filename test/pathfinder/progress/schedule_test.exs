defmodule Pathfinder.Progress.ScheduleTest do
  use ExUnit.Case, async: true

  alias Pathfinder.Progress.{Schedule, StudySession}

  @today ~D[2026-12-10]

  defp session(title, completed_on \\ nil) do
    %StudySession{
      title: title,
      minutes: 20,
      completed_at: completed_on && DateTime.new!(completed_on, ~T[18:00:00], "Etc/UTC")
    }
  end

  defp plan(schedule), do: Enum.map(schedule.upcoming, &{&1.date, &1.session.title})

  test "with no history, sessions start today, one per day" do
    schedule = Schedule.build([session("A"), session("B")], @today)

    assert plan(schedule) == [{~D[2026-12-10], "A"}, {~D[2026-12-11], "B"}]
    assert %{missed_days: 0, recap: nil} = schedule
  end

  test "after a session today, the next one is tomorrow" do
    schedule = Schedule.build([session("A", @today), session("B")], @today)
    assert plan(schedule) == [{~D[2026-12-11], "B"}]
  end

  test "studying yesterday counts as no missed day" do
    schedule = Schedule.build([session("A", ~D[2026-12-09]), session("B")], @today)
    assert %{missed_days: 0, recap: nil} = schedule
  end

  test "a missed day moves the plan forward and opens with a recap" do
    schedule = Schedule.build([session("A", ~D[2026-12-08]), session("B")], @today)

    assert schedule.missed_days == 1
    assert plan(schedule) == [{@today, "B"}]
    assert schedule.recap =~ "away a day"
    assert schedule.recap =~ ~s("A")
  end

  test "after a long break the next session is shorter" do
    schedule =
      Schedule.build([session("A", ~D[2026-12-02]), session("B"), session("C")], @today)

    assert schedule.missed_days == 7
    assert [%{session: %{minutes: 15}}, %{session: %{minutes: 20}}] = schedule.upcoming
    assert schedule.recap =~ "shorter"
  end
end
