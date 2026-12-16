# Prints the absolute path of each file that the tool call of a hook event wrote, one per line.
# Claude Code and Grok send the file in tool_input.file_path, and Grok may give it relative to
# cwd. Codex edits with apply_patch, and the patch names each file it adds, updates or moves.
#
# Agents often edit with sed or python. Claude Code lists those files in bashEditDiff, but only
# for files under the session's working directories. Codex sends tool_response as a string, and
# neither Codex nor Grok lists them. A command that changes more than 3 files is a git checkout,
# rebase or generator, not a hand edit, and formatting its files would touch code nobody wrote.
(.cwd // env.PWD) as $cwd
| def absolute: if startswith("/") then . else $cwd + "/" + . end;
  (.tool_input.file_path // empty | absolute),
  ((.tool_response | objects | .bashEditDiff.changedFiles) // [] | select(length <= 3) | .[]),
  (if .tool_name == "apply_patch" then
     .tool_input.command // "" | scan("(?m)^\\*\\*\\* (?:Add File|Update File|Move to): (.+)$")[0]
     | absolute
   else empty end)
