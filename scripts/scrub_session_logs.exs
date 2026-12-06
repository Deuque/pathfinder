# Copies Claude Code session logs into agent-sessions/, keeping only the
# conversation and removing what the brief says must not be shared: local
# paths, emails, account ids, and workspace context unrelated to the project.
#
#   mix run --no-start scripts/scrub_session_logs.exs ~/.claude/projects/<project>/*.jsonl
#
# Names to remove besides the login name go in .scrub-terms (gitignored), one per line.

defmodule Scrub do
  @kept_types ["user", "assistant", "system", "summary"]
  @dropped_keys ~r/account|organi[sz]ation|userid|email/i

  # Context Claude Code attaches about the rest of the author's machine.
  @private_markers [
    "gitStatus",
    "MEMORY.md",
    "userEmail",
    "node_type: memory",
    "StudioProjects",
    "habit_hop",
    "HabitHop",
    "Fuelnotes",
    "run_comp",
    "client fintech",
    "beneficiary",
    "biometric",
    "Recent commits:"
  ]
  @removed "[removed: context about the author's workspace outside this project]"

  @replacements [
    {~r/AIza[0-9A-Za-z_-]{30,}/, "[api key]"},
    {~r/sk-ant-[0-9A-Za-z_-]{20,}/, "[api key]"},
    {~r/gh[pousr]_[0-9A-Za-z]{30,}/, "[api key]"},
    {~r/[\w.+-]+@[\w-]+\.[\w.-]+/, "[email]"},
    {~r/((?:account|organization)Uuid[\\"]*:[\\"]*)[0-9a-f-]{36}/, "\\1[id]"},
    {~r{/(private/)?var/folders/[^\s"'`)]+}, "<tmp>"},
    {~r{/private/tmp/[^\s"'`)]+}, "<tmp>"},
    {~r{/Users/[^/\s"'`]+}, "~"},
    {~r/-Users-[\w-]+/, "<project>"},
    {~r/\bDeuque\b/, "[account]"}
  ]

  def run(paths) do
    File.mkdir_p!("agent-sessions")

    for path <- paths do
      out = Path.join("agent-sessions", Path.basename(path))

      entries = path |> File.stream!() |> Enum.map(&JSON.decode!/1)
      Process.put(:ids, owner_ids(entries) ++ private_terms())

      kept =
        for entry <- entries, entry["type"] in @kept_types do
          entry |> clean() |> JSON.encode!()
        end

      File.write!(out, Enum.map(kept, &[&1, "\n"]))
      IO.puts("#{out}: #{length(kept)} entries")
    end
  end

  defp private_terms do
    extra = if File.exists?(".scrub-terms"), do: File.read!(".scrub-terms"), else: ""
    terms = [Path.basename(System.user_home!()) | String.split(extra, "\n", trim: true)]
    for term <- terms, do: Regex.compile!("\\w*" <> Regex.escape(String.trim(term)) <> "\\w*", "i")
  end

  # The account and organization ids, and their short prefixes, wherever they appear.
  defp owner_ids(entries) do
    for %{"type" => "session-owner"} = owner <- entries,
        {key, id} <- owner,
        key =~ ~r/Uuid$/ and is_binary(id),
        uniq: true,
        do: Regex.compile!(Regex.escape(String.slice(id, 0, 8)) <> "[0-9a-f-]*")
  end

  defp clean(%{"type" => "image", "source" => _} = image),
    do: %{image | "source" => %{"type" => "omitted"}}

  defp clean(%{} = map) do
    for {key, value} <- map,
        not Regex.match?(@dropped_keys, key),
        into: %{},
        do: {key, clean(value)}
  end

  defp clean(list) when is_list(list), do: Enum.map(list, &clean/1)
  defp clean(text) when is_binary(text), do: text |> drop_private() |> replace()
  defp clean(other), do: other

  defp drop_private(text) do
    if private?(text) do
      text =
        Regex.replace(~r{<system-reminder>.*?</system-reminder>}s, text, fn block ->
          if private?(block), do: "<system-reminder>#{@removed}</system-reminder>", else: block
        end)

      if private?(text), do: @removed, else: text
    else
      text
    end
  end

  defp private?(text), do: String.contains?(text, @private_markers)

  defp replace(text) do
    replacements = @replacements ++ Enum.map(Process.get(:ids, []), &{&1, "[id]"})

    Enum.reduce(replacements, text, fn {pattern, with}, acc ->
      Regex.replace(pattern, acc, with)
    end)
  end
end

Scrub.run(System.argv())
