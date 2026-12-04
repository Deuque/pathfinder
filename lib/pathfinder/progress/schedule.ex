defmodule Pathfinder.Progress.Schedule do
  @moduledoc """
  Puts the remaining ~20-minute sessions on days, one per day, starting from
  today. Missed days never pile up as overdue work: the plan slides forward,
  the next session opens with a recap, and after a long break it is shortened.
  """

  alias Pathfinder.Progress.StudySession

  @long_break_days 3
  @eased_minutes 15

  @type t :: %{
          missed_days: non_neg_integer(),
          recap: String.t() | nil,
          upcoming: [%{date: Date.t(), session: StudySession.t()}]
        }

  @doc "`sessions` must be in path order."
  @spec build([StudySession.t()], Date.t()) :: t()
  def build(sessions, today) do
    {done, todo} = Enum.split_with(sessions, & &1.completed_at)
    last_done = Enum.max_by(done, & &1.completed_at, DateTime, fn -> nil end)
    last_day = last_done && DateTime.to_date(last_done.completed_at)
    missed = if last_day, do: max(Date.diff(today, last_day) - 1, 0), else: 0
    start = if last_day == today, do: Date.add(today, 1), else: today

    upcoming =
      todo
      |> ease_first(missed)
      |> Enum.with_index()
      |> Enum.map(fn {session, i} -> %{date: Date.add(start, i), session: session} end)

    %{missed_days: missed, recap: recap(missed, last_done), upcoming: upcoming}
  end

  defp ease_first([first | rest], missed) when missed >= @long_break_days,
    do: [%{first | minutes: min(first.minutes, @eased_minutes)} | rest]

  defp ease_first(sessions, _missed), do: sessions

  defp recap(0, _last_done), do: nil

  defp recap(missed, last_done) do
    days = if missed == 1, do: "a day", else: "#{missed} days"

    eased =
      if missed >= @long_break_days,
        do: " Today's session is shorter to ease you back in.",
        else: ""

    "Welcome back. You were away #{days}, so nothing is overdue: the plan moved forward. " <>
      "Spend 5 minutes going over \"#{last_done.title}\" before you start." <> eased
  end
end
