#!/usr/bin/env bash
# Assert that the built mobile bundle carries every client-visible change on
# the OpenChamber fork's jk branch.
#
# The source is the fork's jk/v* tag, so what reaches the bundle is decided by
# the build. This check covers the step after the build: that the bundle
# Capacitor packages is the one built from that tree, not a stale dist. It is
# per change on purpose: one marker for the whole build goes vacuous whenever
# upstream absorbs that change and proves nothing about the rest.
#
# packages/openchamber/markers.json lists, per change slug, strings its built
# client code contains. Changes without a user-visible string have no entry.
#
# Usage: assert-openchamber-markers.sh <dist-dir>
set -euo pipefail

dist="${1:?usage: assert-openchamber-markers.sh <dist-dir>}"
script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
markers="$script_dir/../packages/openchamber/markers.json"

if [[ ! -d "$dist" ]]; then
  echo "error: no built dist at $dist" >&2
  exit 1
fi
if [[ ! -f "$markers" ]]; then
  echo "error: no marker manifest at $markers" >&2
  exit 1
fi

# Shape of the manifest: every entry names a change and at least one marker,
# and no change is listed twice.
node - "$markers" <<'EOF'
const fs = require('fs');
const manifest = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const seen = new Set();
let failed = false;
for (const entry of manifest.changes ?? []) {
  if (typeof entry.change !== 'string' || !entry.change) {
    console.error(`error: an entry has no change name: ${JSON.stringify(entry)}`);
    failed = true;
    continue;
  }
  if (seen.has(entry.change)) {
    console.error(`error: ${entry.change} is listed twice`);
    failed = true;
  }
  seen.add(entry.change);
  if (!Array.isArray(entry.markers) || !entry.markers.length || entry.markers.some((m) => typeof m !== 'string' || !m)) {
    console.error(`error: ${entry.change} has no markers`);
    failed = true;
  }
}
if (!seen.size) {
  console.error('error: markers.json lists no changes');
  failed = true;
}
if (failed) process.exit(1);
EOF

failed=0
while IFS=$'\t' read -r change marker; do
  if ! grep -RqF -- "$marker" "$dist"; then
    echo "error: marker for $change ('$marker') is absent from $dist" >&2
    failed=1
  fi
done < <(node -e '
const manifest = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
for (const entry of manifest.changes) {
  for (const marker of entry.markers) process.stdout.write(`${entry.change}\t${marker}\n`);
}
' "$markers")

if [[ "$failed" -ne 0 ]]; then
  echo "error: the mobile bundle is missing at least one client-visible change" >&2
  exit 1
fi

echo "openchamber markers: ok"
