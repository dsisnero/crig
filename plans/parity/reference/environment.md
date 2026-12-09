# Environment and gate troubleshooting

**Status: maintained reference.** Read only when this topic is relevant.
Current work and gate counts live in [the roadmap](../../parity.md).

**Restart after checking the drive** (this checkout lives on the external
`exFAT` volume `extreme_ssd`, which has dropped repeatedly under sustained IO —
see [Environment](../../parity.md#environment) for the symptoms and the recovery):

```bash
mount | grep extreme_ssd     # must show diskNsM on /Volumes/extreme_ssd
git status --short           # only .env.enc.json and shard.lock, never staged
git log --oneline -3         # the last completed feature commit
make format && CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache make lint test
make inventory               # green: 4,066 rows
```

An `Input/output error`, a `Device not configured` mid-run (a lint that dies on
`temp/crystal-cache/…`, a `crystal spec` that errors across dozens of examples
and then cannot read its own working directory), a missing working directory, or
a `crystal spec` that dies compiling its own temp binary is the **volume**, not a
red test: remount (`diskutil mount /dev/diskN sM`, retrying; First Aid if it
refuses), then re-run the gate. A remount often needs nothing more than waiting:
the mount table can still list the volume while every IO fails, so verify with a
write (`echo x > /Volumes/extreme_ssd/probe && rm …`) before believing it, and
re-run the gate serially rather than alongside another run. Find the device with `diskutil list | grep extreme_ssd`. Two details
worth knowing: `diskutil mount` can print `Volume on diskNsM failed to mount`
while the volume nevertheless appears — check `ls /Volumes` and write a file
before believing it — and the tool layer cannot shell into a working directory
that does not exist, so while the volume is out the session has to move
(`session_move`) to a path that does, remount, and move back.

`make clean` clears the cache/temp artifacts an interrupted run leaves — but on
this volume deleting a few hundred of them can itself stall, so retry it (a
plain `rm -rf temp/crystal-cache` can hang for minutes and time the tool call
out; it does not need to finish before the gates run, because the gates set
`CRYSTAL_CACHE_DIR` and never read that directory). Keep
the Crystal cache **off** the volume too:
`CRYSTAL_CACHE_DIR=/private/tmp/crig-<topic>-cache make lint test`. A stale
`temp/crystal-cache` left inside the repo (the Makefile's default when the
variable is unset) makes even `ameba` fail with `Unable to get file info:
'temp/crystal-cache/…dwarf': Input/output error`, which reads like a lint
failure and is not one.

A run blocked on this volume sits at **0% CPU** for a long time and still
finishes: a full `crystal spec` took 37 minutes at the end of a session that had
already dropped the drive three times. Check `ps -o etime,%cpu` before deciding
a run is hung, and let it run — killing it wastes the whole compile.

Expect `ameba` 644 files and `crystal spec` 4,849 examples after Phase 6 slice 5
(2026-11-28), with zero failures/errors. A full `crystal spec`
takes 3–10 minutes on this volume; two compiles must never share a `CRYSTAL_CACHE_DIR` (the second
overwrites the first's runner binary and the first dies with `crystal-run-spec
.tmp: No such file or directory`, which is not a test failure). The disk matters
too: when `/private/tmp` fills up, three probe-building cells in `evals_spec` and
`examples_spec` fail with `No space left on device` — clear the stale
`/private/tmp/crig-*-cache` directories and re-run.

**System-volume exhaustion (6B.5, 2026-12-03).** The full suite reached all
5,700 examples with zero assertion failures but temporary-file/link/probe errors
when the system volume ran out of space. Clearing this project's disposable
caches was insufficient while other work continued. Verification passed using a
new 1 GiB RAM-backed HFS+ volume for both CRYSTAL_CACHE_DIR and
CRIG_PROBE_CACHE_DIR, debug symbols disabled in a temporary compiler wrapper,
and completed compiler/probe object directories removed after compilation.
Every test and probe still ran. The temporary volume was detached afterwards;
the successful log lives at
`temp/verification/gemini-interactions-gates-2026-12-03.log`.
A RAM cache is an off-repo-volume alternative when system space is exhausted:
create a fresh RAM device, format only that newly returned device, and detach
that same device after all compiler/test processes finish. Do not reuse a saved
device number from a prior session.

**A second exhaustion (13D, 2026-12-09).** The system volume hit 100% (267 MiB
free) and two full-suite runs were lost: one sat at **0% CPU** for 23 minutes
(a disk-full stall looks exactly like the volume-out stall above — check
`df -h /System/Volumes/Data` before deciding a run is hung), and one failed
three probe-building cells with linker/`No space left on device` errors. The
caches under `/private/tmp` were under 0.6 GB; clearing unrelated user caches
(`~/Library/Caches/com.openai.codex`, 3 GB) restored 5 GiB and the suite passed.
Check free space *before* starting a full run, not after it fails.

Two artifacts of a past outage are expected and are **not** problems: a
`temp.broken/` directory at the checkout root (a filesystem-damaged
`temp/crystal-cache`, renamed and excluded through `.git/info/exclude` until a
`diskutil repairVolume` can clear it) and, on the volume, whatever
`git status --short` reports for `.env.enc.json` and `shard.lock` — never stage
either.

### Environment

**The gates need no credentials.** Every spec that exercises a `from_env`
stubs its variables for the duration of the example (the `*_with_env` helpers),
so `make format`, `make lint` and `make test` pass on a machine with no keys at
all. Never add a spec that reads a real key.

**A damaged `temp/crystal-cache` is worse than a dropped mount.** The volume has
also damaged a directory *entry* rather than the mount: `temp/crystal-cache`
became unreadable, unremovable and unrenameable (`Invalid argument` on `ls`,
`rm`, `rmdir` and `mv`, while a write at the volume root still worked), which
failed all nine probe-backed examples and then `ameba` (`Unable to get file
info: 'temp/crystal-cache'`) even though nothing in the checkout was wrong. The
probe cache now lives under `Dir.tempdir` (`CRIG_PROBE_CACHE_DIR` overrides it,
`chore:` commit 825fef4), so the suite can no longer create one inside the
checkout; the leftover directory was renamed to `temp.broken/`, which is
excluded through `.git/info/exclude` until a `diskutil repairVolume` can clear
it. If `ameba` or `git status` starts warning about a path under `temp/`, this
is what it is.

A **live probe** (an `examples/*.cr`, a manual `from_env` call, or typing the
next slice's request against the real API) does need the provider's variable
exported. The ones the recently landed families read:

| Provider | Variable | Read by |
| --- | --- | --- |
| typesafeai (Jev) | `JEV_TOKEN` | `Typesafeai::JevConfig.from_env` (a blank value is refused: `"JEV_TOKEN credential is empty"`) |
| Cohere | `COHERE_API_KEY` | `CohereConfig.from_env` |
| VoyageAI | `VOYAGE_API_KEY` | `VoyageAiConfig.from_env` |
| Anthropic | `ANTHROPIC_API_KEY` (+ `ANTHROPIC_BASE_URL`) | `AnthropicConfig.from_env` |
| Gemini | `GEMINI_API_KEY` | `GeminiConfig.from_env` |
| Azure | `AZURE_API_KEY` / `AZURE_TOKEN`, `AZURE_ENDPOINT`, `AZURE_API_VERSION` | `Azure::Client.from_env` |

Every other family names its variable in its dialect or config (`api_key_env`),
so read it there rather than trusting a list that drifts.

**Where to put a key** so a fresh login shell has it: `~/.zshenv` (zsh sources it
for every shell). The Jev endpoint and model are configuration, not env —
override them with `JevConfig#with_endpoint` / `#model`.
