# AGENTS.md — Yakamoz

Yakamoz is a standalone repository. Product, feature, and architecture detail:
[README.md](README.md).

Non-sandboxed, single-user macOS SwiftUI client for Gnostic networks (ADR 0004). The client
(`YakamozNetwork`) finds Nodes, runs Turns on their Timelines, and stores no network content.
There is no local chat (ADR 0005). [ADR 0006](docs/adr/0006-timeline-hosting-by-platform.md)
keeps any Mac service in a separate process. Only an isolated iPhone target may host
a foreground Node, subject to a supported Gnostic release. Existing import and
storage rules still apply to the Mac.

## Build notes

All commands run from this directory and go through the [`Makefile`](Makefile), which wraps
`xcodegen` + `xcodebuild` with a project-local `DerivedData`/`SourcePackages` path:

```bash
make generate   # regenerate Yakamoz.xcodeproj from project.yml
make build      # generate + build the app
make test       # generate + run the full test suite (macOS destination)
make verify     # generate + headless xcodebuild test, failing if zero tests execute

make test TEST_FILTER=NetworkTurnRunnerTests   # single suite
make check            # import rules that the compiler cannot check; needs no build
make test-network     # the same tests without a build of the app: the fast loop
make snapshots        # PNG + accessibility text of each UI scene into .build/snapshots
make run              # run the app with private data and settings
make e2e              # private MQTT broker and a real Gnostic Node
make e2e TRANSPORT=zenoh  # private Zenoh router on Apple Silicon
```

`TEST_FILTER` matches the type name of a suite; `make test` fails when the filter matches nothing
(xcodebuild exits 0 after running zero tests).

Gotchas: run `make generate` after editing `project.yml`; trust `make verify` (a bare
`swift test` can pass having run **0** tests). A test that needs a `UserDefaults` suite names it
with `temporarySuiteName()`, so that no file stays in the user's `~/Library/Preferences`.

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
running broker. It needs `node`, `npm`, and `mosquitto` (or Nix). On Apple Silicon run both transports for every change to
`LiveGnosticClientTransport.swift` or to the Gnostic pin: elsewhere run MQTT. Offline tests cannot see a wire
change. When it fails, read `.build/node-harness/run/node.log`.

The fixture agent answers `fixture reply: <prompt>`. Markers in the prompt change that:
`[fixture:wait]` runs until it is cancelled (at most 20 s), `[fixture:plan]`,
`[fixture:thought]`, `[fixture:terminal-error]`. It remembers a cancellation for the whole
Timeline, so each live test must create its own Timeline.

After a change to a view, add or update a scene in `Sources/Yakamoz/Debug/SnapshotScenes.swift`,
run `make snapshots`, and look at the PNG files. The `.txt` files hold what VoiceOver reads.
Never start the built app directly: it uses the user's own settings and connects to their broker.
Use `make run`. Never delete files under `~/Library`; files of the former local chat are there
too (ADR 0005).

## Boundaries

`make check` enforces the rules for Gnostic and PositronicKit imports under `Sources`; it does not
read `Tests`. The app target (`Sources/Yakamoz`) holds views and their
wiring. It imports Apple frameworks, `MarkdownUI` and `YakamozNetwork`, never a Gnostic module.
Everything else is in `YakamozNetwork`;
`Sources/YakamozNetwork/Transport/LiveGnosticClientTransport.swift` is the only file under
`Sources/` that imports a Gnostic module (`LiveGnosticClientTransportMappingTests.swift` is
the one test exception; its mapping tests are offline). No file imports a `PositronicKit` module:
Gnostic brings that package along for its Nodes. Match a file's existing test framework; don't mix
within a file.

Dependencies resolve from exact releases or version ranges, never from a local path or a
revision. Gnostic is pinned to 0.5.0-rc.1 (protocol major 3, #42, ADR 0004).
To develop against an
unreleased Gnostic change, use an Xcode local package override in your working copy only; do not
commit a path dependency. Moving the pin is work with its own issue.

## Workflow

Work is tracked as GitHub issues on
[`phynics/Yakamoz`](https://github.com/phynics/Yakamoz/issues); there is no local ticket
directory. The loop is **issue → implement → review → issue → …**.

- **Plan** — put the spec (context, acceptance criteria, verification) in the issue before
  implementing.
- **Implement** — one issue at a time, scoped to the issue; TDD red → green → refactor.
- **Verify** — `make verify` for changes touching `Sources/`, `Tests/`, or `project.yml`,
  before the merge, because CI is turned off. Docs-only changes need `make check`.
- **Review** — fresh context, correctness first; findings become issues unless fixed in the
  same change.
- **Close** — resolution note with verification evidence, then close.

Commit per issue at the end; before committing, run `git status` and warn about unrelated
uncommitted files; stage only the issue's files, never `git add -A`; cite `Refs #N` in the
commit body. Commit and push only when asked.

Full detail: [docs/workflow.md](docs/workflow.md). Vocabulary: [CONTEXT.md](CONTEXT.md).
Decisions: [docs/adr/](docs/adr/).
