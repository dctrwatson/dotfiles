#!/usr/bin/env bash
set -euo pipefail

script=$(cd -- "$(dirname -- "$0")/../bin" && pwd)/git-prune-worktrees
tmp=$(mktemp -d)
tmp=$(cd -- "$tmp" && pwd -P)
trap 'rm -rf -- "$tmp"' EXIT
# Keep tests independent of user aliases, signing, hooks, and configuration.
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

git init -q -b main "$tmp/repo"
cd -- "$tmp/repo"
git config user.name Test
git config user.email test@example.com
git -c commit.gpgsign=false commit -qm initial --allow-empty
for name in clean dirty untracked locked unmerged current; do
  git worktree add -qb "$name" "$tmp/$name tree"
done
git worktree add -q --detach "$tmp/detached"
git worktree lock "$tmp/locked tree"
printf dirty > "$tmp/dirty tree/file"
git -C "$tmp/dirty tree" add file
printf untracked > "$tmp/untracked tree/file"
git -C "$tmp/unmerged tree" -c commit.gpgsign=false commit -qm unmerged --allow-empty

# Missing default ref must fail without removing anything.
if "$script" > "$tmp/missing.log" 2>&1; then
  echo 'Expected missing origin/HEAD to fail' >&2
  exit 1
fi
[ -d "$tmp/clean tree" ]

# Run from a linked worktree to ensure the caller is protected too.
cd -- "$tmp/current tree"
"$script" --dry-run main > "$tmp/dry-run.log"
grep -F "Would remove $tmp/clean tree (clean)" "$tmp/dry-run.log"
[ -d "$tmp/clean tree" ]
"$script" main
[ ! -d "$tmp/clean tree" ]
for name in repo dirty untracked locked unmerged current detached; do
  path="$tmp/$name tree"
  case "$name" in repo|detached) path="$tmp/$name" ;; esac
  [ -d "$path" ]
done
git show-ref --verify --quiet refs/heads/clean
printf 'All prune-worktrees tests passed.\n'
