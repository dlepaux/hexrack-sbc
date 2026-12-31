#!/usr/bin/env bash
# The CI check of a repo whose memories live in Jidoka (JID-360, DOT-287): it fails when the
# tree holds a file memory again, so a pull request adding one is refused even when it was
# written past the hooks (by hand, off David's Macs, or in a cage).
#
#   fails   a root memory/ folder holding any file, and a MEMORY.md anywhere: the shapes of
#           Claude Code's file memory and of its index.
#   passes  everything else, a memory/ folder below the root included, such as a source
#           module (jidoka's crates/jidoka-server/src/memory/): memory-guard.sh refuses only a
#           memory/ at a migrated scope, the folder whose .claude/settings.json turns memory off,
#           which in a repo is its root.
#
# Names compare case-insensitively, as APFS does, so a Memory/ made on a Mac fails here too.
# The tree is git's: the tracked files, and the untracked ones not ignored, so a run on a Mac
# catches a file before it is committed, and a CI checkout holds only tracked files anyway.
# Committed by DOT-291 as the migrated repo's .claude/memory-check.sh, run from its root:
#
#     bash .claude/memory-check.sh
set -uo pipefail

root=$(git rev-parse --show-toplevel 2>/dev/null) || {
  echo "memory-check: not inside a git work tree, so the tree cannot be read" >&2
  exit 2
}
cd "$root" || exit 2

# memories: each path of the tree that is a file memory, one per line.
memories() {
  local path lower
  # Read NUL by NUL: a name may hold a newline, which a line split would cut into names that
  # do not exist, and the memory would pass.
  git ls-files -z --cached --others --exclude-standard | while IFS= read -r -d '' path; do
    # A file deleted from the work tree but still in the index is no memory left behind.
    [ -e "$path" ] || continue
    lower=$(printf '%s' "$path" | tr '[:upper:]' '[:lower:]')
    case "$lower" in
      memory/* | memory.md | */memory.md) printf '%s\n' "$path" ;;
    esac
  done
}

found=$(memories)
if [ -n "$found" ]; then
  echo "memory-check: this repo's memories live in Jidoka (memory_add), never in files; remove:" >&2
  printf '%s\n' "$found" | sed 's/^/  /' >&2
  exit 1
fi
echo "memory-check: no file memory in the tree"
