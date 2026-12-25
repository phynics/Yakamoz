# AGENTS.md — Yakamoz

Yakamoz is a standalone repository. Product, feature, and architecture detail:
[README.md](README.md).

Local, non-sandboxed, single-user macOS SwiftUI showcase app driving `PositronicKit`.
No server — local workspaces live on disk; the optional Gnostic client (`YakamozNetwork`)
only browses a remote network and persists nothing locally (ADR 0002).

## Build notes

All commands run from this directory and go through the [`Makefile`](Makefile), which wraps
`xcodegen` + `xcodebuild` with a project-local `DerivedData`/`SourcePackages` path:

```bash
make generate   # regenerate Yakamoz.xcodeproj from project.yml
make build      # generate + build the app
make test       # generate + run the full test suite (macOS destination)
make verify     # generate + headless xcodebuild test, failing if zero tests execute

make test TEST_FILTER=InspectableChatIntegrationTests   # single suite/class, either bundle
make check            # import rules that the compiler cannot check; needs no build
make test-network     # YakamozNetwork tests only: the fast loop for network work
make snapshots        # PNG + accessibility text of each UI scene into .build/snapshots
make run              # run the app with private data and settings
make e2e              # opt-in live tests against a private broker and a real Gnostic Node
```

`TEST_FILTER` matches a suite/class name in **either** test bundle; `make test` fails when the
filter matches nothing (xcodebuild exits 0 after running zero tests).

Gotchas: run `make generate` after editing `project.yml`; trust `make verify` (a bare
`swift test` can pass having run **0** tests); if a build fails with `missing Metal
Toolchain`, run `xcodebuild -downloadComponent MetalToolchain` once.

Gotcha — XcodeGen presets (issue #35): xcodegen finds its `SettingPresets` relative to the
path it was *invoked* by, so a symlinked install (e.g. a Nix profile's
`/etc/profiles/per-user/$USER/bin/xcodegen`) silently loads none. Without presets or pins,
xcodebuild compiles "Debug" with `-O` and no `DEBUG`, stripping `assert`/`assertionFailure`,
so tests pass locally and trap in CI. Keep the `settings.configs.debug`/`release` pins in
`project.yml`; the Makefile invokes xcodegen by its resolved real path (override with
`XCODEGEN=`) and `make generate` fails fast if the generated pbxproj lacks
`SWIFT_OPTIMIZATION_LEVEL = "-Onone"` / `DEBUG`. To confirm a build,
`grep -- '-Onone' .build/verify-xcodebuild.log`.

`make e2e` is excluded from `make verify` and CI. `Scripts/node-harness.sh` starts a private
broker and a Node with deterministic Runtimes, so it needs no LLM, no `~/.gnostic`, and no
running broker. It needs `node`, `npm`, and `mosquitto` (or Nix). Run it for every change to
`LiveGnosticClientTransport.swift` or to the Gnostic pin: offline tests cannot see a wire
change. When it fails, read `.build/node-harness/run/node.log`.

The fixture agent answers `fixture reply: <prompt>`. Markers in the prompt change that:
`[fixture:wait]` runs until it is cancelled (at most 20 s), `[fixture:plan]`,
`[fixture:thought]`, `[fixture:terminal-error]`. It remembers a cancellation for the whole
Timeline, so each live test must create its own Timeline.

After a change to a view, add or update a scene in `Sources/Yakamoz/Debug/SnapshotScenes.swift`,
run `make snapshots`, and look at the PNG files. The `.txt` files hold what VoiceOver reads.
Never start the built app directly: it opens the user's own store in
`~/Library/Application Support/me.atkn.Yakamoz`. Use `make run`.

## Boundaries

App target (`Sources/Yakamoz`) imports only SwiftUI/SwiftData/`YakamozCore`/`YakamozNetwork`,
never a `PositronicKit` or Gnostic type (README "Architecture boundary"). The Gnostic
client lives in `YakamozNetwork`, which depends on `YakamozCore` one-way;
`Sources/YakamozNetwork/Transport/LiveGnosticClientTransport.swift` is the only file under
`Sources/` that imports a Gnostic module (`LiveGnosticClientTransportMappingTests.swift` is
the one test exception; its mapping tests are offline). Put reusable logic in `YakamozCore`/`YakamozNetwork` or upstream in
`PositronicKit`, not the app. Match a file's existing test framework; don't mix within a
file.

Dependencies resolve from released versions: `PositronicKit` is pinned in `project.yml` to
an exact semver (`exactVersion`), never a local path. To develop against an unreleased
PositronicKit change, use an Xcode local package override in your working copy only; do not
commit a path dependency. `Gnostic` 0.5.0 is unreleased, so `Gnostic` may use a `revision:`
pin until it ships (#42, ADR 0004); path dependencies stay banned. It is pinned to commit
`b4c7aa533f24b8397414b3f1415d0a0d553522d0` (protocol major 3), which is built against
`PositronicKit` `7.0.0-rc.3`, the version Yakamoz pins. Moving either pin requires moving
the other in the same commit, because SwiftPM admits exactly one exact pin per package.

## Workflow

Work is tracked as GitHub issues on
[`phynics/Yakamoz`](https://github.com/phynics/Yakamoz/issues); there is no local ticket
directory. The loop is **issue → implement → review → issue → …**.

- **Plan** — put the spec (context, acceptance criteria, verification) in the issue before
  implementing.
- **Implement** — one issue at a time, scoped to the issue; TDD red → green → refactor.
- **Verify** — `make verify` for changes touching `Sources/`, `Tests/`, or `project.yml`;
  CI gates docs-only changes.
- **Review** — fresh context, correctness first; findings become issues unless fixed in the
  same change.
- **Close** — resolution note with verification evidence, then close.

Commit per issue at the end; before committing, run `git status` and warn about unrelated
uncommitted files; stage only the issue's files, never `git add -A`; cite `Refs #N` in the
commit body. Commit and push only when asked.

Full detail: [docs/workflow.md](docs/workflow.md). Vocabulary: [CONTEXT.md](CONTEXT.md).
Decisions: [docs/adr/](docs/adr/).
