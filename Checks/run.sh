#!/bin/bash
# Builds opennotch together with its checks in a temporary copy and runs them. Your own settings and files are not touched.
#   Checks/run.sh logic                     every logic check
#   Checks/run.sh pictures out-folder [names]   draws the pages, pop-ups and settings into PNG files
#   Checks/run.sh build                     only builds the checks
#   Checks/run.sh stress                    opens, closes and changes everything many times and watches memory
set -euo pipefail
cd "$(dirname "$0")/.."
W="${TMPDIR:-/tmp}/opennotch-checks"; mkdir -p "$W/Sources"
rsync -a --delete Sources/opennotch "$W/Sources/"; cp Package.swift "$W/"; [ -d Resources ] && rsync -a Resources "$W/"
cp Checks/*.swift "$W/Sources/opennotch/"
find "$W/Sources" -name '*.swift' -exec sed -i '' 's/private(set) //g' {} +
sed -i '' 's/^        app.run()/        if Checks.run() { return }; app.run()/' "$W/Sources/opennotch/App/Main.swift"
swift build --package-path "$W" 2>&1 | grep -E "swift:[0-9]+:[0-9]+: error|Build complete" | sort -u || true
B=$(swift build --package-path "$W" --show-bin-path)
python3 Resources/make.py "$B" >/dev/null
[ "${1:-}" = build ] && exit 0
OPENNOTCH_DATA=$(mktemp -d) "$B/opennotch" --checks "$@" --snapshot-look
