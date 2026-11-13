#!/usr/bin/env bash
set -euo pipefail

script=$(cd -- "$(dirname -- "$0")/../bin" && pwd)/git-prune-worktrees
tmp=$(mktemp -d)
tmp=$(cd -- "$tmp" && pwd -P)
trap 'rm -rf -- "$tmp"' EXIT
# Keep tests independent of user aliases, signing, hooks, and configuration.
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

git init -q --bare "$tmp/remote"
git init -q -b main "$tmp/repo"
cd -- "$tmp/repo"
git config user.name Test
git config user.email test@example.com
git -c commit.gpgsign=false commit -qm initial --allow-empty
git remote add origin "$tmp/remote"
git push -qu origin main
for name in clean dirty untracked locked active current never-pushed local-upstream; do
  git worktree add -qb "$name" "$tmp/$name tree"
  case "$name" in
    never-pushed|local-upstream) ;;
    *) git push -qu origin "$name" ;;
  esac
done
git branch --set-upstream-to=main local-upstream
git worktree add -q --detach "$tmp/detached"
git worktree lock "$tmp/locked tree"
printf dirty > "$tmp/dirty tree/file"
git -C "$tmp/dirty tree" add file
printf untracked > "$tmp/untracked tree/file"

# Use an actual multi-commit squash merge, with the branch deleted remotely.
printf first > "$tmp/clean tree/file"
git -C "$tmp/clean tree" add file
git -C "$tmp/clean tree" -c commit.gpgsign=false commit -qm first
printf second >> "$tmp/clean tree/file"
git -C "$tmp/clean tree" -c commit.gpgsign=false commit -qam second
git push -q origin clean
git merge --squash clean
git -c commit.gpgsign=false commit -qm squash
# Delete refs directly so only the script's fetch prunes local tracking refs.
for name in main clean dirty untracked locked current; do
  git --git-dir="$tmp/remote" update-ref -d "refs/heads/$name"
done
git show-ref --verify --quiet refs/remotes/origin/clean

# Run from a linked worktree to ensure the caller is protected too.
cd -- "$tmp/current tree"
"$script" --dry-run > "$tmp/dry-run.log"
grep -F "Would remove $tmp/clean tree (clean)" "$tmp/dry-run.log"
[ -d "$tmp/clean tree" ]
if git show-ref --verify --quiet refs/remotes/origin/clean; then
  echo 'Expected fetch to prune the deleted upstream' >&2
  exit 1
fi
"$script"
[ ! -d "$tmp/clean tree" ]
for name in repo dirty untracked locked active current never-pushed local-upstream detached; do
  path="$tmp/$name tree"
  case "$name" in repo|detached) path="$tmp/$name" ;; esac
  [ -d "$path" ]
done
git show-ref --verify --quiet refs/heads/clean

# The prune-branches alias must remove worktrees before deleting their branches.
alias_value=$(git config --file "$(dirname -- "$script")/../gitconfig" alias.prune-branches)
git init -q -b main "$tmp/combined-repo"
cd -- "$tmp/combined-repo"
git config user.name Test
git config user.email test@example.com
git -c commit.gpgsign=false commit -qm initial --allow-empty
git remote add origin "$tmp/remote"
git worktree add -qb combined "$tmp/combined tree"
git push -qu origin combined
git --git-dir="$tmp/remote" update-ref -d refs/heads/combined
PATH="$(dirname -- "$script"):$PATH" git -c "alias.prune-branches=$alias_value" prune-branches
[ ! -d "$tmp/combined tree" ]
if git show-ref --verify --quiet refs/heads/combined; then
  echo 'Expected prune-branches to delete the branch too' >&2
  exit 1
fi
[ -d "$tmp/combined-repo" ]
printf 'All prune-worktrees tests passed.\n'
