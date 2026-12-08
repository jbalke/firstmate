#!/usr/bin/env bash
# Live drive of bin/fm-fleet-sync.sh against a disposable lab home.
set -u
WT=$1
LAB=$(mktemp -d "${TMPDIR:-/tmp}/fm-lab.XXXXXX")
"$WT/bin/fm-lab-home.sh" create "$LAB" >/dev/null
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=protocol.file.allow GIT_CONFIG_VALUE_0=always
export GIT_AUTHOR_NAME=lab GIT_AUTHOR_EMAIL=lab@example.invalid GIT_COMMITTER_NAME=lab GIT_COMMITTER_EMAIL=lab@example.invalid
SRC="$LAB/src"; mkdir -p "$SRC"
g() { git "$@" >/dev/null 2>&1; }
sync() { echo "\$ FM_HOME=\$LAB bin/fm-fleet-sync.sh vega-os"; env -u NO_MISTAKES_GATE -u FM_ROOT_OVERRIDE -u FM_PROJECTS_OVERRIDE FM_HOME="$LAB" "$WT/bin/fm-fleet-sync.sh" vega-os 2>&1; echo "(exit $?)"; }
st() { echo "\$ git -C projects/vega-os status --porcelain"; git -C "$P" status --porcelain; echo "armory HEAD: $(git -C "$P/armory" rev-parse --short=12 HEAD)  recorded: $(git -C "$P" rev-parse --short=12 HEAD:armory)"; }
# leaf (nested), armory (contains leaf), vega-os (contains armory)
g init -b main "$SRC/leaf"; echo 1 > "$SRC/leaf/f"; g -C "$SRC/leaf" add f; g -C "$SRC/leaf" commit -m leaf1
g clone --bare "$SRC/leaf" "$SRC/leaf.git"
g init -b main "$SRC/armory"; echo 1 > "$SRC/armory/a"; g -C "$SRC/armory" add a
g -C "$SRC/armory" submodule add "file://$SRC/leaf.git" leaf; g -C "$SRC/armory" commit -m armory1
g clone --bare "$SRC/armory" "$SRC/armory.git"
g init -b main "$SRC/vega-os"; echo 1 > "$SRC/vega-os/v"; g -C "$SRC/vega-os" add v
g -C "$SRC/vega-os" submodule add "file://$SRC/armory.git" armory; g -C "$SRC/vega-os" commit -m vegaos1
g clone --bare "$SRC/vega-os" "$SRC/vega-os.git"
P="$LAB/projects/vega-os"
g clone --recurse-submodules "file://$SRC/vega-os.git" "$P"
PUB="$SRC/pub"; g clone --recurse-submodules "file://$SRC/vega-os.git" "$PUB"
# publish: advance leaf, armory (bumping leaf pin), vega-os (bumping armory pin)
advance() {
  local n=$1
  ( cd "$PUB/armory/leaf" && g checkout main && echo "$n" > f && g commit -am "leaf$n" && g push origin main )
  ( cd "$PUB/armory" && g checkout main && echo "$n" > a && g add a leaf && g commit -m "armory$n" && g push origin main )
  ( cd "$PUB" && echo "$n" > v && g add v armory && g commit -m "vegaos$n" && g push origin main )
}
echo "## lab home: $LAB (fixture: vega-os -> armory -> leaf, all on file:// origins)"

echo; echo "### S1 happy path: fast-forward that moves armory (and nested leaf) pin"
advance 2
sync; st; echo "leaf HEAD: $(git -C "$P/armory/leaf" rev-parse --short=12 HEAD) recorded-in-armory: $(git -C "$P/armory" rev-parse --short=12 HEAD:leaf)"

echo; echo "### S2 field repro: clone already STUCK with only ' M armory' drift (old behavior), then sync self-repairs"
advance 3
g -C "$P" fetch origin; g -C "$P" merge --ff-only origin/main   # superproject moves, submodule does not (what old fleet-sync did)
advance 4
st
sync; st

echo; echo "### S3 adversarial: drifted armory with its own edits -> left as is, STUCK, edits kept"
advance 5; g -C "$P" fetch origin; g -C "$P" merge --ff-only origin/main; advance 6
echo edit >> "$P/armory/a"
st; sync; st; echo "armory/a still edited: $(git -C "$P/armory" diff --stat | tail -1)"
git -C "$P/armory" checkout -- a

echo; echo "### S4 adversarial: drifted armory on an unpublished commit -> left as is, STUCK, commit kept"
before_unpub=$(git -C "$P/armory" rev-parse HEAD)
( cd "$P/armory" && echo local > local.txt && g add local.txt && g commit -m unlanded )
unpub=$(git -C "$P/armory" rev-parse --short=12 HEAD)
st; sync; st; echo "armory HEAD still unlanded commit $unpub: $(git -C "$P/armory" rev-parse --short=12 HEAD)"
g -C "$P/armory" reset --hard "$before_unpub"

echo; echo "### S5 adversarial: drift beside another change in the clone (untracked file) -> nothing moved, STUCK"
echo x > "$P/stray.txt"
st; sync; st; rm -f "$P/stray.txt"

echo; echo "### S6 adversarial: nested leaf under drifted armory has edits -> check blocks, armory not moved"
echo nested-edit >> "$P/armory/leaf/f"
st; sync; st; echo "leaf edit kept: $(git -C "$P/armory/leaf" diff --stat | tail -1)"
git -C "$P/armory/leaf" checkout -- f

echo; echo "### S7 cleanup confirm: with blockers removed, the same drift self-repairs"
st; sync; st
rm -rf "$LAB"; echo; echo "lab removed: $([ -e "$LAB" ] && echo no || echo yes)"
