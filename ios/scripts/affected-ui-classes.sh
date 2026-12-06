#!/bin/bash
# Prints the UI test classes the commits since BASE can break, one line, space separated; "ALL" when everything must run.
# Usage: scripts/affected-ui-classes.sh BASE_COMMIT.
# A commit names its classes itself with a `Tests: ClassA ClassB` line anywhere in its message (`Tests: NONE` when no UI test can break). Without one
# the classes come from the files it changed, through scripts/ui-test-map.txt; a file the map does not know, and any change to the
# server, bridge or fixture, make it ALL, so a commit that says nothing costs time, never coverage.
set -euo pipefail
cd "$(dirname "$0")/.."
base="${1:?usage: affected-ui-classes.sh BASE_COMMIT [HEAD_COMMIT]}"; head="${2:-HEAD}"
root="$(git rev-parse --show-toplevel)"
classes=()
for commit in $(git -C "$root" rev-list --reverse "$base..$head"); do
  declared="$(git -C "$root" log -1 --format=%B "$commit" | sed -n 's/^Tests:[[:space:]]*//p' | tr '\n' ' ')"
  if [ -n "${declared// /}" ]; then
    [ "${declared// /}" = NONE ] || classes+=($declared)
    continue
  fi
  while IFS= read -r file; do
    case "$file" in
      ios/*) rel="${file#ios/}" ;;
      bridge.mjs|server.mjs|grid.mjs|tests/browser-fixture.mjs) echo ALL; exit 0 ;;
      *) continue ;;
    esac
    matched=""
    while IFS=$'\t' read -r pattern targets; do
      case "$pattern" in ''|'#'*) continue ;; esac
      if [[ "$rel" =~ $pattern ]]; then
        matched=1
        [ "$targets" != ALL ] || { echo ALL; exit 0; }
        [ "$targets" = NONE ] && break
        classes+=(${targets//\\1/${BASH_REMATCH[1]:-}})
        break
      fi
    done < scripts/ui-test-map.txt
    [ -n "$matched" ] || { echo ALL; exit 0; }
  done < <(git -C "$root" diff-tree --no-commit-id --name-only -r "$commit")
done
printf '%s\n' ${classes[@]+"${classes[@]}"} | sort -u | tr '\n' ' ' | sed 's/ $//'
echo
