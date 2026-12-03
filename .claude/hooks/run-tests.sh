#!/usr/bin/env bash
# PostToolUse hook: after Claude edits a Python file in src/ or tests/, run the tests.
# On failure, exit 2 shows Claude the failures so it fixes them before going on.

# The edited file, with Windows backslashes turned into slashes.
file=$(jq -r '.tool_input.file_path // empty | gsub("\\\\"; "/")')
echo "$file" | grep -Eq '/(src|tests)/.*\.py$' || exit 0

cd "$CLAUDE_PROJECT_DIR" || exit 0
python=venv/Scripts/python
[ -x "$python" ] || python=venv/bin/python
[ -x "$python" ] || exit 0  # no venv: nothing to run the tests with

if ! output=$("$python" -m pytest -q -x --no-header -p no:warnings 2>&1); then
  echo "Tests fail after this edit:" >&2
  echo "$output" | tail -30 >&2
  exit 2
fi
exit 0
