#!/usr/bin/env bash
# PreToolUse hook: before Claude runs "git commit" or "git push", scan for secrets
# with gitleaks and block the command if any are found (exit 2).
# Findings are redacted, so a secret is never printed into the conversation.

command=$(jq -r '.tool_input.command // empty')

# Only commands that commit or push; everything else runs unchecked.
echo "$command" | grep -Eq '\bgit\b.*\b(commit|push)\b' || exit 0

if ! command -v gitleaks >/dev/null 2>&1; then
  echo "gitleaks is not installed (or not on PATH), so this commit/push was blocked." >&2
  exit 2
fi

cd "$CLAUDE_PROJECT_DIR" || exit 2

if echo "$command" | grep -Eq '\bcommit\b'; then
  # What the commit can include: changes to tracked files, plus new files
  # that are not gitignored. ("git add && git commit" in one command stages
  # files only after this hook runs, so the staged diff alone is not enough.)
  report=$({
    git diff HEAD
    git ls-files --others --exclude-standard -z | xargs -0 -r cat
  } | gitleaks stdin --redact --no-banner --no-color -v 2>&1) || {
    echo "Secrets found in the changes to be committed. Commit blocked:" >&2
    echo "$report" >&2
    exit 2
  }
fi

if echo "$command" | grep -Eq '\bpush\b'; then
  # Every commit that is not on the remote yet.
  report=$(gitleaks git --log-opts="HEAD --not --remotes" --redact --no-banner --no-color -v . 2>&1) || {
    echo "Secrets found in commits not yet pushed. Push blocked:" >&2
    echo "$report" >&2
    exit 2
  }
fi

exit 0
