#!/usr/bin/env bash
# Checks the import rules of AGENTS.md "Boundaries".
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

failed=0
# forbid <reason> <pattern of modules> <folder> [file name that may import them]
forbid() {
    local found
    found=$(grep -rnE "^[[:space:]]*(@[a-zA-Z_]+(\([^)]*\))?[[:space:]]+)*([a-z]+[[:space:]]+)?import[[:space:]]+([a-z]+[[:space:]]+)?($2)" "$3" --include='*.swift' | grep -vE "${4:-^$}" || true)
    if [[ -n "$found" ]]; then
        printf 'error: %s\n%s\n' "$1" "$found" >&2
        failed=1
    fi
}

forbid 'only LiveGnosticClientTransport.swift imports a Gnostic module' \
    'Gnostic|Axoloty' Sources '/LiveGnosticClientTransport\.swift:'
forbid 'the app target imports no PositronicKit module' 'PositronicKit|PK[A-Z]' Sources/Yakamoz
forbid 'YakamozNetwork does not use PositronicKit' 'PositronicKit|PK[A-Z]' Sources/YakamozNetwork
forbid 'YakamozCore does not know the network client' 'YakamozNetwork' Sources/YakamozCore

if git grep -nE '^[[:space:]]+path:' -- project.yml | grep -q .; then
    echo 'error: project.yml has a path dependency; use a released version' >&2
    failed=1
fi
((failed == 0)) && echo 'boundaries: ok'
exit "$failed"
