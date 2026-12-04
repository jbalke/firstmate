#!/usr/bin/env bash
# build-home.sh <home> <count>: disposable FM home with <count> grouped merged-PR records
set -eu
home=$1 count=$2 NOW=2026-09-16T08:00:00Z HEAD_A=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
mkdir -p "$home/data" "$home/state" "$home/config" "$home/projects" "$home/fakebin"
printf '# Backlog\n\n## Queued\n' > "$home/data/backlog.md"
printf '#!/bin/sh\nexit 1\n' > "$home/fakebin/tmux"
printf '#!/bin/sh\necho "gh $*" >> "$FM_HOME/gh-calls.log"; exit 1\n' > "$home/fakebin/gh"
chmod +x "$home/fakebin/"*
for i in $(seq 1 "$count"); do
  id=task-$i proj=proj-$((i % 7))
  dir="$home/data/tasks/$proj/$id"; mkdir -p "$dir"
  printf -- '- [x] %s - Contribution %s https://github.com/o/r/pull/%s (repo: sample) (kind: ship)\n' "$id" "$id" "$i" >> "$home/data/backlog.md"
  jq -n --arg task "$id" --arg url "https://github.com/o/r/pull/$i" --arg head "$HEAD_A" --arg at "$NOW" '
    {schema:"fm-contributions.v1",task:$task,records:[{
      url:$url,kind:"pr",checked_at:$at,error:null,pending:[],seen:[],verdict:null,
      observation:{head:$head,state:"merged",draft:false,mergeable:"mergeable",
        review_decision:"APPROVED",can_merge:false,
        checks:[{name:"test",id:1,status:"completed",conclusion:"success",started_at:$at}],
        reviews:[],events:[]}}]}' > "$dir/contributions.json"
done
