#!/bin/bash
# PreToolUse hook on Edit, Write, MultiEdit and NotebookEdit: in a migrated scope, memories
# live only in Jidoka (JID-360, DOT-289). David, 2026-12-15: "No more file memories ONly into
# jidoka". A scope is migrated when its .claude/settings.json sets `autoMemoryEnabled: false`,
# the documented switch of Claude Code's own memory. The env var CLAUDE_CODE_DISABLE_AUTO_MEMORY=0
# turns that memory back on over the key, so this hook holds the rule the key states.
#
#   refused  a write to <scope>/memory/ (or the folder itself) or <scope>/MEMORY.md, where
#            <scope> is migrated; and a write under <config>/projects/<slug>/memory/, where
#            <slug> is the forward encoding of the session's root (its git root, the main
#            checkout's for a worktree, else the folder the session started in) and that root
#            is migrated. A slug is never decoded.
#   allowed  everything else: an unmigrated scope, a lookalike memory/ outside the migrated
#            root or below it in a subfolder, and every delete (no tool here deletes).
#
# Paths are made absolute against the session's folder, symlinks are followed, and names
# compare case-insensitively, as APFS does. Both the path as written and as resolved are
# checked, so a memory/ that is itself a link still counts.
#
# This file is the repo template (claude/templates/memory-denial/, committed into a migrated
# repo's .claude/hooks/ by DOT-287) and needs nothing but bash, jq and git: no shparse, which is
# absent in cages. Declared limit: off David's Macs, a shell redirect into memory/ is not
# refused, since only the user-scope claude/hooks/memory-guard.sh reads Bash (DOT-289
# DECISION). That hook sources this file for the path rules, so they are written once.
#
# Without jq nothing can be read, so the write goes on and a line says so.

# A word to name the session folder by when it is unknown, so an empty one never reads as /.
memory_unknown=-

memory_lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

# memory_normalise <absolute path>: without . or .. parts, from the text alone.
memory_normalise() {
  local part out="" parts
  IFS=/ read -ra parts <<<"$1"
  for part in "${parts[@]}"; do
    case "$part" in '' | .) ;; ..) out="${out%/*}" ;; *) out="$out/$part" ;; esac
  done
  printf '%s\n' "${out:-/}"
}

# memory_physical <absolute path>: the path with a link at its end followed (8 hops at most)
# and its existing folders resolved, so /tmp and /private/tmp compare equal. The rest of the
# path does not exist yet and stays as written.
memory_physical() {
  local p rest="" hops=0 link
  p=$(memory_normalise "$1")
  while [ -L "$p" ] && [ "$hops" -lt 8 ]; do
    link=$(readlink "$p") || break
    case "$link" in /*) p=$(memory_normalise "$link") ;; *) p=$(memory_normalise "${p%/*}/$link") ;; esac
    hops=$((hops + 1))
  done
  while [ ! -d "$p" ]; do rest="/${p##*/}$rest"; p="${p%/*}"; [ -n "$p" ] || p=/; done
  p=$(cd "$p" 2>/dev/null && pwd -P) || return 1
  memory_normalise "$p$rest"
}

# memory_migrated <folder>: status 0 when its .claude/settings.json turns Claude Code's memory off.
memory_migrated() {
  # The boolean false only: a string "false" is a typo Claude Code does not read as off.
  jq -e '.autoMemoryEnabled == false' "$1/.claude/settings.json" >/dev/null 2>&1
}

# memory_in_tree <absolute path>: prints the migrated scope whose memory/ or MEMORY.md the path
# is, or fails. Any folder named memory along the path is a candidate, its parent the scope.
memory_in_tree() {
  local path=$1 scope="" part parts
  IFS=/ read -ra parts <<<"${path#/}"
  for part in "${parts[@]}"; do
    if [ "$(memory_lower "$part")" = memory ] && memory_migrated "${scope:-/}"; then
      printf '%s\n' "${scope:-/}"; return 0
    fi
    scope="$scope/$part"
  done
  [ "$(memory_lower "${path##*/}")" = memory.md ] || return 1
  scope=${path%/*}
  memory_migrated "${scope:-/}" || return 1
  printf '%s\n' "${scope:-/}"
}

# memory_roots <session folder>: the folders Claude Code names the session's native memory by,
# one per line: the git root and, for a worktree, the main checkout's, else the folder itself.
memory_roots() {
  local top common
  top=$(git -C "$1" rev-parse --show-toplevel 2>/dev/null) || { printf '%s\n' "$1"; return 0; }
  printf '%s\n' "$top"
  common=$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 0
  case "$common" in */.git) [ "${common%/.git}" = "$top" ] || printf '%s\n' "${common%/.git}" ;; esac
}

# memory_native_dirs <session folder>: each native memory folder of a migrated root, one per
# line, under every config folder Claude Code may use.
memory_native_dirs() {
  local root slug config
  [ "$1" != "$memory_unknown" ] || return 0
  while IFS= read -r root; do
    if [ -z "$root" ] || ! memory_migrated "$root"; then continue; fi
    slug=$(printf '%s' "$root" | sed 's/[^A-Za-z0-9]/-/g')
    for config in "${CLAUDE_CONFIG_DIR:-}" "$HOME/.claude"; do
      [ -n "$config" ] && printf '%s\n' "$config/projects/$slug/memory"
    done
  done < <(memory_roots "$1")
}

# memory_under <path> <folder>: status 0 when the path is the folder or inside it, in any case.
memory_under() {
  local p d
  p=$(memory_lower "$1") d=$(memory_lower "$2")
  [ "$p" = "$d" ] || case "$p" in "$d"/*) ;; *) return 1 ;; esac
}

# memory_refusal <session folder> <absolute path>: prints why a write there is refused, or fails.
memory_refusal() {
  local forms form dir dirs scope
  forms=$(memory_normalise "$2"; memory_physical "$2")
  case "$(memory_lower "$forms")" in *memory*) ;; *) return 1 ;; esac
  dirs=$(memory_native_dirs "$1")
  while IFS= read -r form; do
    if scope=$(memory_in_tree "$form"); then
      echo "$2 is the memory of $scope, a migrated scope ($scope/.claude/settings.json sets autoMemoryEnabled: false)"
      return 0
    fi
    while IFS= read -r dir; do
      [ -n "$dir" ] || continue
      if memory_under "$form" "$dir" || memory_under "$form" "$(memory_physical "$dir")"; then
        echo "$2 is Claude Code's native memory of a migrated root ($dir)"
        return 0
      fi
    done <<<"$dirs"
  done <<<"$forms"
  return 1
}

# memory_refuse <guard> <why>: the refusal, exit 2.
memory_refuse() {
  echo "$1: this write is refused, because $2. In a migrated scope memories live in Jidoka, not in files (claude/CLAUDE.md, Memory; DOT-289). Deleting a memory file stays allowed." >&2
  exit 2
}

# memory_session_folder <cwd from the hook input>: the folder the session started in,
# physical, or $memory_unknown.
memory_session_folder() {
  local dir=${CLAUDE_PROJECT_DIR:-$1}
  [ -n "$dir" ] || dir=$PWD
  (cd "$dir" 2>/dev/null && pwd -P) || printf '%s\n' "$memory_unknown"
}

memory_guard_file_edit() {
  local input cwd path session why
  command -v jq >/dev/null 2>&1 \
    || { echo "memory-guard: jq is missing, so this write is not checked against migrated memory folders." >&2; exit 0; }
  input=$(cat)
  path=$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<<"$input" 2>/dev/null) || exit 0
  [ -n "$path" ] || exit 0
  cwd=$(jq -r '.cwd // empty' <<<"$input" 2>/dev/null)
  session=$(memory_session_folder "$cwd")
  case "$path" in
    /*) ;;
    *) path="${cwd:-$PWD}/$path" ;;
  esac
  why=$(memory_refusal "$session" "$path") || exit 0
  memory_refuse memory-guard "$why"
}

# Run as a hook, not when the user-scope memory-guard.sh sources this file for its rules.
[ "${BASH_SOURCE[0]}" != "$0" ] || memory_guard_file_edit
