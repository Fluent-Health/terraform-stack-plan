#!/usr/bin/env bash
# Guards a public repository against personal or internal details in a pull request.
#
#   public-hygiene.sh <base-ref> <head-ref>
#
# Checks only what the pull request adds (commits and added lines between the merge
# base and the head), so text already in the tree does not fail it:
#   1. every commit's author and committer email is a GitHub no-reply address;
#   2. no added line holds an email address outside the example domains;
#   3. no added line holds a *.run.app host (a deployed service URL);
#   4. no added line matches $DENYLIST_REGEX, an extended regex of internal names kept
#      outside the repository (a secret). Skipped when it is empty.
# Exits 1 and lists every finding as file:line when a check fails.
set -euo pipefail

base="${1:?usage: public-hygiene.sh <base-ref> <head-ref>}"
head="${2:?usage: public-hygiene.sh <base-ref> <head-ref>}"
merge_base="$(git merge-base "$base" "$head")"
failed=0

# Lock files and vendored licence texts name upstream authors; they are not ours to edit.
exclude=(':(exclude)go.sum' ':(exclude)rust/Cargo.lock' ':(exclude)web/ui/yarn.lock'
  ':(exclude)rust/THIRD_PARTY_NOTICES' ':(exclude).github/scripts/public-hygiene.sh')

# Added lines as "file:line:text".
added() {
  git diff --unified=0 --no-color "$merge_base" "$head" -- . "${exclude[@]}" |
    awk '
      /^\+\+\+ / { file = substr($0, 7); next }
      /^@@ /     { split($3, a, ","); line = substr(a[1], 2) + 0; next }
      /^\+/      { print file ":" line ":" substr($0, 2); line++ }
    '
}

report() {
  local title="$1" found="$2"
  [ -z "$found" ] && return 0
  echo "::error::${title}"
  echo "$found"
  failed=1
}

# 1. Commit identities.
bad_commits="$(git log --format='%h %ae %ce' "$merge_base..$head" |
  awk '{ for (i = 2; i <= 3; i++) if ($i !~ /@users\.noreply\.github\.com$/ && $i != "noreply@github.com") { print; next } }')"
report "Commits must use a GitHub no-reply email for author and committer" "$bad_commits"

lines="$(added)"

# 2. Email addresses. An address needs an alphabetic top-level domain, so version pins
#    such as tool@1.2.3 and action@<sha> are not addresses.
email='[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}'
allowed='@([A-Za-z0-9-]+\.)*(example\.(com|org|net)|example|test|invalid|localhost)$|@users\.noreply\.github\.com$|^noreply@(github|anthropic)\.com$|@([a-z]|(example|acme|my|test|project)[a-z0-9-]*)\.iam\.gserviceaccount\.com$'
bad_emails="$(printf '%s\n' "$lines" | while IFS= read -r l; do
  for addr in $(printf '%s\n' "$l" | grep -oE "$email" || true); do
    printf '%s\n' "$addr" | grep -qiE "$allowed" || {
      printf '%s\n' "$l" | cut -c1-200
      break
    }
  done
done)"
report "Added lines hold an email address outside the example domains (use user@example.com)" "$bad_emails"

# 3. Deployed service URLs.
bad_urls="$(printf '%s\n' "$lines" | grep -E '[A-Za-z0-9-]+\.run\.app' | grep -vE 'example[a-z0-9-]*\.run\.app|<[^>]*>\.run\.app' | cut -c1-200 || true)"
report "Added lines hold a run.app host (use a placeholder such as serve-example.run.app)" "$bad_urls"

# 4. Internal names, from a list kept outside the repository.
if [ -n "${DENYLIST_REGEX:-}" ]; then
  bad_names="$(printf '%s\n' "$lines" | grep -iE "$DENYLIST_REGEX" | cut -d: -f1,2 || true)"
  report "Added lines match the internal-name list (file:line only; the names are not printed)" "$bad_names"
else
  echo "DENYLIST_REGEX is not set: skipping the internal-name check."
fi

[ "$failed" -eq 0 ] && echo "public-hygiene: nothing found in $(git rev-list --count "$merge_base..$head") commit(s)."
exit "$failed"
