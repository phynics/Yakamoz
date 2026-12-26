#!/usr/bin/env bash
# Axoloty 1.6.1, docs/dependencies/zenoh.md. Keep the router and SDK at the
# qualified version together. Never install either into a system directory.
set -euo pipefail
cd "$(dirname "$0")/.."
version=1.10.0
component=${1:?expected zenoh-c or zenoh}
case "$component" in
    zenoh-c) digest=0f5aed4e9e618b13d37518c8c19fb03210050843ca0cf7b6105f367a6c32a97c ;;
    zenoh)   digest=00432b7efe7e84a230bad98b0995b5c2ab3757e8501c126f3b2d239fc0931610 ;;
    *) exit 2 ;;
esac

root="$PWD/.build/zenoh"
archive="$component-$version-aarch64-apple-darwin-standalone.zip"
mkdir -p "$root"
work=$(mktemp -d "$root/tmp.XXXXXX")
trap 'rm -rf "$work"' EXIT
curl --fail --location --silent --show-error --retry 3 -o "$work/$archive" \
    "https://github.com/eclipse-zenoh/$component/releases/download/$version/$archive"
(cd "$work" && echo "$digest  $archive" | shasum -a 256 -c -)

dest="$root/$component"
if [[ "$component" == zenoh ]]; then
    unzip -oq "$work/$archive" zenohd -d "$dest"
    touch "$dest/zenohd" # installation time for make, not the archive date
else
    # Link statically. The upstream dylib names a path on the release builder.
    unzip -oq "$work/$archive" 'include/*' lib/libzenohc.a -d "$dest"
    mkdir -p "$dest/lib/pkgconfig"
    { printf 'prefix=%s\n' "$dest"
      unzip -p "$work/$archive" lib/pkgconfig/zenohc.pc | sed '/^prefix=/d'
    } > "$dest/lib/pkgconfig/zenohc.pc"
fi
