#!/usr/bin/env bash
set -u
WT=$1
LAB=$(mktemp -d "${TMPDIR:-/tmp}/fm-lab.XXXXXX")
"$WT/bin/fm-lab-home.sh" create "$LAB" >/dev/null
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=protocol.file.allow GIT_CONFIG_VALUE_0=always
export GIT_AUTHOR_NAME=lab GIT_AUTHOR_EMAIL=lab@example.invalid GIT_COMMITTER_NAME=lab GIT_COMMITTER_EMAIL=lab@example.invalid
SRC="$LAB/src"; mkdir -p "$SRC"
g() { git "$@" >/dev/null 2>&1; }
sync() { echo "\$ FM_HOME=\$LAB bin/fm-fleet-sync.sh vega-os"; env -u NO_MISTAKES_GATE -u FM_ROOT_OVERRIDE -u FM_PROJECTS_OVERRIDE FM_HOME="$LAB" "$WT/bin/fm-fleet-sync.sh" vega-os 2>&1; echo "(exit $?)"; }
st() { echo "\$ git status --porcelain"; git -C "$P" status --porcelain; echo "armory HEAD $(git -C "$P/armory" rev-parse --short=12 HEAD) recorded $(git -C "$P" rev-parse --short=12 HEAD:armory)"; }
for r in armory docs; do g init -b main "$SRC/$r"; echo 1 > "$SRC/$r/f"; g -C "$SRC/$r" add f; g -C "$SRC/$r" commit -m "${r}1"; g clone --bare "$SRC/$r" "$SRC/$r.git"; done
g init -b main "$SRC/vega-os"; echo 1 > "$SRC/vega-os/v"; g -C "$SRC/vega-os" add v
g -C "$SRC/vega-os" submodule add "file://$SRC/armory.git" armory; g -C "$SRC/vega-os" submodule add "file://$SRC/docs.git" docs; g -C "$SRC/vega-os" commit -m v1
g clone --bare "$SRC/vega-os" "$SRC/vega-os.git"
P="$LAB/projects/vega-os"; g clone --recurse-submodules "file://$SRC/vega-os.git" "$P"
PUB="$SRC/pub"; g clone --recurse-submodules "file://$SRC/vega-os.git" "$PUB"
advance() { ( cd "$PUB/armory" && g checkout main && echo "$1" > f && g commit -am "a$1" && g push origin main ); ( cd "$PUB" && echo "$1" > v && g add v armory && g commit -m "v$1" && g push origin main ); }

echo "### S8 adversarial: armory drifted (safe) + sibling docs on its pin but with an untracked file -> nothing moved"
advance 2; g -C "$P" fetch origin; g -C "$P" merge --ff-only origin/main; advance 3
echo junk > "$P/docs/untracked.txt"
st; sync; st
rm -f "$P/docs/untracked.txt"

echo; echo "### S9 detached-HEAD recovery, already current, pin differs -> re-attached and submodule follows"
g -C "$P" submodule update --checkout armory
g -C "$P" fetch origin
g -C "$P" checkout --detach HEAD~1 2>/dev/null; g -C "$P" submodule update --checkout armory
g -C "$P" branch -D main
echo "superproject detached at $(git -C "$P" rev-parse --short HEAD); local main deleted"
st; sync; st; echo "branch: $(git -C "$P" branch --show-current)"
rm -rf "$LAB"; echo; echo "lab removed: $([ -e "$LAB" ] && echo no || echo yes)"
