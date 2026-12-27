#!/usr/bin/env bash
# Starts a private broker and a Gnostic Node with deterministic Runtimes, runs a command,
# and stops everything. The broker and the Node use only .build. The build tools use their
# normal caches.
#
#   Scripts/node-harness.sh <command> [arguments]
#
# The command gets YAKAMOZ_E2E_PORT, YAKAMOZ_E2E_MOSQUITTO, YAKAMOZ_E2E_GNOSTIC and
# YAKAMOZ_E2E_CONFIG, and the same names with the prefix TEST_RUNNER_, which xcodebuild
# passes to the tests.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
gnostic="$root/.build/SourcePackages/checkouts/Gnostic"
work="$root/.build/node-harness"
run="$work/run"

die() { printf 'node-harness: %s\n' "$1" >&2; exit 1; }

[[ $# -gt 0 ]] || die "give the command to run"
[[ -d "$gnostic" ]] || die "no Gnostic checkout at $gnostic; run 'make build' first"
command -v node >/dev/null || die "node was not found; install Node.js 22 or later"
command -v npm >/dev/null || die "npm was not found; install Node.js 22 or later"

transport=${TRANSPORT:-mqtt}
case "$transport" in
    mqtt) ;;
    zenoh) [[ -x "${ZENOHD:-}" ]] || die "Zenoh needs zenohd" ;;
    *) die "TRANSPORT must be mqtt or zenoh" ;;
esac

# ConnectionLiveTests always exercise MQTT login and broker recovery.
mosquitto=$(command -v mosquitto || true)
if [[ -z "$mosquitto" ]] && command -v nix-build >/dev/null; then
    mosquitto="$(nix-build '<nixpkgs>' -A mosquitto --no-out-link | grep -v -- '-\(dev\|lib\|man\|doc\)$' | head -n 1)/bin/mosquitto"
fi
[[ -x "$mosquitto" ]] || die "mosquitto was not found; run 'brew install mosquitto'"

# The checkout stays clean: SwiftPM owns it and refuses to update a modified one.
swift build --package-path "$gnostic" --scratch-path "$work/gnostic-build" --product gnostic
rm -rf "$run" "$work/agent"
mkdir -p "$run/state" "$run/projects/demo" "$run/workspace" "$work/agent"
printf 'fixture\n' >"$run/workspace/README.md"
# Not a cache: SwiftPM makes the files of a checkout read-only, so a second copy would fail.
cp "$gnostic"/Tests/Fixtures/ACPAgent/{agent.mjs,package.json,package-lock.json} "$work/agent/"
(cd "$work/agent" && npm ci --silent --no-audit --no-fund)

port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')

# A backend setting is always a string. A list or an object must be a string that holds JSON.
python3 - "$run/config.json" "$run" "$work/agent/agent.mjs" "$port" "$transport" <<'PY'
import json, sys

path, run, agent, port, transport = sys.argv[1:]
identifier = lambda suffix: f"00000000-0000-4000-8000-0000000000{suffix}"

def runtime(suffix, name, timeline, **environment):
    environment["GNOSTIC_ACP_FIXTURE_STATE"] = f"{run}/agent-{suffix}.json"
    return {
        "id": identifier(suffix), "kind": "acp-client", "name": name, "description": "", "metadata": {},
        "backend": {
            "kind": "acp-client", "schemaVersion": 1, "secrets": {},
            "settings": {
                "command": "/usr/bin/env",
                "args": json.dumps(["node", agent]),
                "env": json.dumps(environment),
                "projectRoots": json.dumps([f"{run}/projects"]),
            },
        },
        "defaultTimelineID": identifier(timeline),
    }

def timeline(suffix, title, runtime):
    return {"id": identifier(suffix), "kind": "timeline", "title": title,
            "runtimeInstanceID": identifier(runtime), "flags": [], "attachments": []}

json.dump({
    "schemaVersion": 2,
    "broker": {"transport": transport, "host": "127.0.0.1", "port": int(port), "namespace": "yakamoz-e2e"},
    "node": {"id": identifier("a0"), "kind": "node", "approvalMode": "auto", "logLevel": "info"},
    "runtimeInstances": [
        runtime("a1", "Fixture Agent", "b1"),
        runtime("a3", "Asking Agent", "b3", GNOSTIC_ACP_FIXTURE_PERMISSION="1"),
    ],
    # More than either transport advertises. Each overflow candidate asks for permission.
    "timelines": [
        timeline(f"{i:02x}", f"Older {i}", "a3") for i in range(1, 66)
    ] + [timeline("b1", "Fixture Timeline", "a1"), timeline("b3", "Asking Timeline", "a3")],
    "workspaces": [{"id": identifier("c1"), "kind": "filesystem", "name": "Fixture files", "uri": f"{run}/workspace"}],
}, open(path, "w"), indent=2)
PY

pids=()
trap 'kill "${pids[@]}" 2>/dev/null || true; wait 2>/dev/null || true' EXIT
trap 'exit 130' INT TERM

if [[ "$transport" == zenoh ]]; then
    "$ZENOHD" -l "tcp/127.0.0.1:$port" --no-multicast-scouting >"$run/broker.log" 2>&1 &
else
    "$mosquitto" -p "$port" >"$run/broker.log" 2>&1 &
fi
pids+=($!)
if [[ "$transport" == mqtt ]]; then
    # A cold Mosquitto launch can lose the race with the Node's first connect.
    python3 - "$port" <<'PY'
import socket, sys, time

deadline = time.monotonic() + 10
while True:
    try:
        with socket.create_connection(("127.0.0.1", int(sys.argv[1])), timeout=0.5):
            break
    except OSError:
        if time.monotonic() >= deadline:
            sys.exit("node-harness: private broker did not start; see broker.log")
        time.sleep(0.05)
PY
    kill -0 "${pids[0]}" 2>/dev/null || die "the private broker exited; see broker.log"
fi
GNOSTIC_STATE_HOME="$run/state" "$work/gnostic-build/debug/gnostic" serve --config "$run/config.json" >"$run/node.log" 2>&1 &
node_pid=$!
pids+=("$node_pid")

for ((second = 0; ; second++)); do
    grep -q 'advertised objects' "$run/node.log" && break
    kill -0 "$node_pid" 2>/dev/null || { cat "$run/node.log" >&2; die "the Node stopped"; }
    ((second < 90)) || { cat "$run/node.log" >&2; die "the Node was not ready after 90 s"; }
    sleep 1
done
printf 'node-harness: Node ready on port %s; logs in %s\n' "$port" "$run"

export TEST_RUNNER_YAKAMOZ_E2E_TRANSPORT=$transport YAKAMOZ_E2E_TRANSPORT=$transport
export YAKAMOZ_E2E_PORT=$port YAKAMOZ_E2E_MOSQUITTO=$mosquitto
export YAKAMOZ_E2E_GNOSTIC="$work/gnostic-build/debug/gnostic" YAKAMOZ_E2E_CONFIG="$run/config.json"
export TEST_RUNNER_YAKAMOZ_E2E_PORT=$port TEST_RUNNER_YAKAMOZ_E2E_MOSQUITTO=$mosquitto
export TEST_RUNNER_YAKAMOZ_E2E_GNOSTIC=$YAKAMOZ_E2E_GNOSTIC TEST_RUNNER_YAKAMOZ_E2E_CONFIG=$YAKAMOZ_E2E_CONFIG
status=0
"$@" || status=$?
((status == 0)) || printf 'node-harness: the command failed; see %s/node.log\n' "$run" >&2
exit "$status"
