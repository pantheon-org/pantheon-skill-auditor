#!/usr/bin/env bash
# shellcheck disable=SC2016 # the backticks in single quotes are Markdown, not a command
#
# coderabbit-access-issue.sh
#
# Moving a repository to PR-Agent removes `.coderabbit.yaml`, but CodeRabbit is a GitHub App and keeps commenting until a person removes
# its access. When CodeRabbit commented on this pull request, this script files one issue with the steps for that.
# It files nothing while the default branch has a `.coderabbit.yaml` (the switch has not landed, or CodeRabbit is still wanted), while an
# issue with the title is open, when one was closed as not planned or as a duplicate, or when this pull request was opened before the last
# one was completed. set-issue-fields.sh sets the Priority and Effort of a new issue and moves it to the first planned Status.
# Run by .github/workflows/pr-agent.yml after the review. Advisory: a call that fails is a `::warning::`, and the script exits 0.
#
# Env: GH_TOKEN (a token with issues: write), GH_REPO (owner/name)
#      PR_NUMBER  the pull request
#      PRIORITY_FIELD_ID, EFFORT_FIELD_ID
#                 the organisation's numeric issue field ids (optional; a field whose id is not set is skipped)

set -euo pipefail

: "${GH_REPO:?GH_REPO is required (owner/name)}"
: "${PR_NUMBER:?PR_NUMBER is required}"

TITLE="chore(review): remove the CodeRabbit app's access to this repository"

body="$(mktemp)"
errors="$(mktemp)"
trap 'rm -f "$body" "$errors"' EXIT

# give_up <what failed>: an unread fact never files an issue.
give_up() {
  echo "::warning::CodeRabbit access: could not $1, so no issue was filed: $(tr '\n' ' ' < "$errors")"
  exit 0
}

comments="$(gh api --paginate "repos/$GH_REPO/issues/$PR_NUMBER/comments?per_page=100" \
  -q '.[] | select(.user.login == "coderabbitai[bot]") | .user.login' 2> "$errors")" || give_up "read the comments of #$PR_NUMBER"
[ -n "$comments" ] || exit 0

if gh api "repos/$GH_REPO/contents/.coderabbit.yaml" > /dev/null 2> "$errors"; then exit 0; fi
grep -q 'HTTP 404' "$errors" || give_up "look for .coderabbit.yaml on the default branch"

# "stop" when an issue forbids another one, else the time the last one was completed, or nothing.
known="$(gh issue list --repo "$GH_REPO" --state all --limit 1000 --json title,state,stateReason,closedAt -q "[.[] | select(.title == \"$TITLE\")]
  | if any(.[]; .state == \"OPEN\" or .stateReason != \"COMPLETED\") then \"stop\" else (map(.closedAt) | max // \"\") end" 2> "$errors")" ||
  give_up "list the issues"
[ "$known" != stop ] || exit 0
if [ -n "$known" ]; then
  opened="$(gh api "repos/$GH_REPO/pulls/$PR_NUMBER" -q .created_at 2> "$errors")" || give_up "read when #$PR_NUMBER was opened"
  # Both are UTC times in one format, so they sort as text.
  [[ "$opened" > "$known" ]] || exit 0
fi

{
  echo '## Gap'
  echo
  echo 'PR-Agent reviews the pull requests of this repository (`options.reviewBot`), but the CodeRabbit GitHub App still has access, so it keeps commenting. Rendering the scaffold removes `.coderabbit.yaml`, not the access of an app: only a person can do that.'
  echo
  echo '## Evidence'
  echo
  echo "- \`coderabbitai\` commented on #$PR_NUMBER, and the default branch has no \`.coderabbit.yaml\`."
  echo
  echo '## Proposed change'
  echo
  echo "Remove this repository from the app's access. Do not uninstall or suspend the app: other repositories may use it."
  echo
  echo "1. Open https://github.com/$GH_REPO, signed in as an owner of the account or organisation \`${GH_REPO%%/*}\`. If you are not an owner, ask one to do this."
  cat << 'STEPS'
2. Click **Settings** under the name of the repository. If there is no **Settings** tab, you do not have the access this needs.
3. In the sidebar, under "Integrations", click **GitHub Apps**.
4. Next to the CodeRabbit app (`coderabbitai`), click **Configure**. This opens the settings of the account or organisation, and GitHub may ask you to confirm your sign-in.
5. Under "Repository access", check that **Only select repositories** is selected. If **All repositories** is selected, stop and comment here: changing it affects every repository.
6. Remove this repository from the list of selected repositories. Leave the others as they are.
7. Click **Save**.

To check it worked, open the next pull request here: `coderabbitai` posts no new comment, and PR-Agent still posts its review. Comments already posted stay.

To undo it, follow the same steps and select this repository again.

Official documentation: [Reviewing and modifying installed GitHub Apps](https://docs.github.com/en/apps/using-github-apps/reviewing-and-modifying-installed-github-apps#modifying-repository-access)

To keep CodeRabbit beside PR-Agent, close this issue as not planned: it is not filed again.

## Consumer impact

None: a GitHub setting of this repository only.

## Acceptance criteria

- [ ] The CodeRabbit app no longer has access to this repository
- [ ] A pull request opened afterwards has no comment from `coderabbitai`
- [ ] PR-Agent still reviews that pull request

## Conditions of satisfaction

PR-Agent is the only review bot that comments on new pull requests here.

Blocking fact: needs an owner of the account or organisation.
STEPS
} > "$body"

create=(gh issue create --repo "$GH_REPO" --title "$TITLE")
if gh api "repos/$GH_REPO/labels/needs-human" > /dev/null 2>&1; then create+=(--label needs-human); fi
if ! url="$("${create[@]}" --type Task --body-file "$body" 2> "$errors")"; then
  # A personal account has no issue types.
  url="$("${create[@]}" --body-file "$body" 2> "$errors")" || give_up "file the issue"
fi
echo "Filed issue $url."
bash "$(dirname "$0")/set-issue-fields.sh" "${url##*/}" Priority=Medium Effort=Low Status=planned
