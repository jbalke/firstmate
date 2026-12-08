#!/usr/bin/env bash
# Shared submodule pointer-drift repair, used by fm-fleet-sync.sh (project
# clones) and fm-spawn.sh (pooled worktrees). Sourced, never run.
#
# Drift is a submodule checked out at a commit other than the one its parent's
# index records, which a superproject fast-forward or reset leaves behind
# because neither moves submodules. The one safety rule, owned here:
# a drifted submodule moves to the recorded commit only when it has no
# uncommitted changes of its own (nested submodule drift aside) and its current
# commit is on one of its remote-tracking branches, so the move strands no
# unlanded commit. The move is a plain, non-recursive
# `git submodule update --checkout`: never forced, and each nested level is
# checked on its own before it moves. Anything else is left as it was.
# Uninitialized submodules are skipped. A repo without a .gitmodules file costs
# one file test and no git or network call.
#
# The remote-branch test reads local refs and never fetches, so it works
# offline. A remote-tracking ref whose branch was since deleted or force-pushed,
# and never pruned, still counts, so a commit no remote really holds can pass.
# The move does not lose that commit: the stale ref and the submodule's HEAD
# reflog both still reach it.

# fm_submodule_only_drift <repo>: true when <repo> has changes and every one is
# exactly a modified submodule entry (` M <gitlink>`), so nothing else in the
# work tree or index has changed. Porcelain v1 also prints ` M` for a submodule
# with changes inside it; the repair leaves those dirty, so callers recheck.
fm_submodule_only_drift() {
  local repo=$1 status line path
  [ -f "$repo/.gitmodules" ] || return 1
  status=$(git -C "$repo" -c core.quotePath=false status --porcelain 2>/dev/null) || return 1
  [ -n "$status" ] || return 1
  while IFS= read -r line; do
    case $line in ' M '*) path=${line#' M '} ;; *) return 1 ;; esac
    [ "$(git -C "$repo" ls-files --stage -- "$path" 2>/dev/null | cut -c1-6)" = 160000 ] || return 1
  done <<EOF
$status
EOF
}

# fm_submodule_blocker <sub> <current>: print why the submodule checked out at
# <sub> (at <current>, empty when unreadable) must not move; nothing and
# status 1 when it may move.
fm_submodule_blocker() {
  local sub=$1 current=$2
  if [ -n "$(git -C "$sub" status --porcelain --ignore-submodules=all 2>/dev/null | head -1)" ]; then
    echo "uncommitted changes"
  elif [ -z "$current" ] || [ -z "$(git -C "$sub" for-each-ref --count=1 --contains "$current" --format='%(refname)' refs/remotes 2>/dev/null)" ]; then
    echo "commit ${current:0:12} is on no remote branch"
  else
    return 1
  fi
}

# fm_submodule_each <repo>: print "<recorded-sha> <path>" for every initialized
# submodule of <repo>, NUL-terminated.
fm_submodule_each() {
  local repo=$1 entry meta key value pathspecs=()
  [ -f "$repo/.gitmodules" ] || return 0
  # Ask the index about the declared paths only, not every tracked file.
  while read -r key value; do
    pathspecs+=(":(literal)$value")
  done < <(git config -f "$repo/.gitmodules" --get-regexp '^submodule\..*\.path$' 2>/dev/null)
  [ "${#pathspecs[@]}" -gt 0 ] || return 0
  while IFS= read -r -d '' entry; do
    meta=${entry%%$'\t'*}
    case "$meta" in 160000\ *) ;; *) continue ;; esac
    meta=${meta#160000 }
    # An uninitialized submodule has no .git; git -C would walk up to <repo>.
    [ -e "$repo/${entry#*$'\t'}/.git" ] || continue
    printf '%s %s\0' "${meta%% *}" "${entry#*$'\t'}"
  done < <(git -C "$repo" ls-files -s -z -- "${pathspecs[@]}" 2>/dev/null)
}

# fm_submodule_dirty <repo> <path-prefix>: print the path of the first
# initialized submodule at any depth under <repo> with uncommitted changes of
# its own; status 1 when there is none.
fm_submodule_dirty() {
  local repo=$1 prefix=$2 item path
  while IFS= read -r -d '' item; do
    path=${item#* }
    if [ -n "$(git -C "$repo/$path" status --porcelain --ignore-submodules=all 2>/dev/null | head -1)" ]; then
      echo "$prefix$path"
      return 0
    fi
    fm_submodule_dirty "$repo/$path" "$prefix$path/" && return 0
  done < <(fm_submodule_each "$repo")
  return 1
}

# fm_submodule_sync <repo> <label> <move|check> [<path-prefix>]: with move,
# move every drifted submodule of <repo>, nested ones too (depth first), under
# the rule above; with check, move nothing and report every submodule at any
# depth that a move would leave changed: a drifted one the rule blocks or whose
# own submodules carry uncommitted changes, and a non-drifted one with
# uncommitted changes. Pins below a drifted submodule are only known once it
# moves, so check leaves them to the move. Prints one
# "<label>submodule <path>: updated <old>..<new>" or
# "<label>submodule <path>: left as is: <why>" line per such submodule.
# A failed update (including its fetch) leaves that submodule as it was.
# Returns 1 when any submodule was (or would be) left changed.
fm_submodule_sync() {
  local repo=$1 label=$2 mode=$3 prefix=${4:-} item recorded path sub current why nested out rc=0
  while IFS= read -r -d '' item; do
    recorded=${item%% *}
    path=${item#* }
    sub="$repo/$path"
    current=$(git -C "$sub" rev-parse --verify --quiet HEAD 2>/dev/null) || current=""
    if [ "$current" != "$recorded" ]; then
      if ! why=$(fm_submodule_blocker "$sub" "$current") && [ "$mode" = check ] \
        && nested=$(fm_submodule_dirty "$sub" "$prefix$path/"); then
        why="submodule $nested has uncommitted changes"
      fi
      if [ -n "$why" ]; then
        echo "${label}submodule $prefix$path: left as is: $why"
        rc=1
        continue
      fi
      [ "$mode" = move ] || continue
      if ! out=$(git -C "$repo" submodule --quiet update --checkout -- "$path" 2>&1 </dev/null); then
        echo "${label}submodule $prefix$path: left as is: update failed: ${out%%$'\n'*}"
        rc=1
        continue
      fi
      echo "${label}submodule $prefix$path: updated ${current:0:12}..${recorded:0:12}"
    elif [ "$mode" = check ] && [ -n "$(git -C "$sub" status --porcelain --ignore-submodules=all 2>/dev/null | head -1)" ]; then
      echo "${label}submodule $prefix$path: left as is: uncommitted changes"
      rc=1
      continue
    fi
    fm_submodule_sync "$sub" "$label" "$mode" "$prefix$path/" || rc=1
  done < <(fm_submodule_each "$repo")
  return "$rc"
}
