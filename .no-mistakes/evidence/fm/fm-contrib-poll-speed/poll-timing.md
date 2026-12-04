# fm-contributions poll timing: base 9899d6bd vs target d8159ff4

Disposable FM home built by build-home.sh: N merged-PR records under data/tasks/proj-*/task-*/contributions.json,
fake gh (always fails, no network), fake tmux. The real bin/fm-contributions.sh poll ran from `git archive` trees.

| Scenario | base | target |
|---|---|---|
| direct `poll`, 379 records | exit 0, 16.44s | exit 0, 1.07s |
| `arm` + generated state/contributions.check.sh under 30s alarm, 379 records | exit 0, 12.89s | exit 0, 1.06s |
| same shim, 1500 records | **killed by 30s alarm (exit 142, 30.43s)** | exit 0, 4.09s |
| 379 + oversized(>1MiB) + exactly-1MiB + legacy-layout record | exit 0, 15.75s | exit 0, 1.96s |
| 379 + record-file symlink | exit 1 "unsafe contribution record destination", 21.84s | identical refusal, 1.68s |
| 379 + task-dir symlink | exit 1 "contribution directory is a symlink", 19.65s | identical refusal, 2.13s |

Adversarial-mix snapshot (pre-poll) base vs target: byte-identical
{"known":380,"checked":379,"unreadable_records":1,"complete":false} - only the >1MiB record is unreadable,
the exactly-1MiB record and the legacy-layout record are read. Poll stdout identical on both:
  contributions: 1 unreadable durable record(s)
  contributions: observation unavailable for https://github.com/o/r/pull/1 - core read exited 1 ...
Symlinked record target file left untouched on both.
