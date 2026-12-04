#!/bin/bash
#
# First-run smoke test. Creates a throwaway package and runs the commands a new
# user runs first. Needs network access, `swift`, and `git`.
#
#   Scripts/smoke-test.sh                 # tests the `spmx` on PATH
#   SPMX=/path/to/spmx Scripts/smoke-test.sh
#
# Standard input is closed for every spmx call, so an unexpected interactive
# prompt fails the run instead of hanging it.

set -euo pipefail

SPMX="${SPMX:-spmx}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

mkdir "$WORK/MyApp"
cd "$WORK/MyApp"
swift package init --type executable --name MyApp > /dev/null

echo "== version"
"$SPMX" --version < /dev/null

echo "== add by URL, pinned to an older version"
"$SPMX" add https://github.com/Alamofire/Alamofire.git --exact 5.8.0 < /dev/null
grep -q "Alamofire" Package.swift || { echo "FAIL: Alamofire not in Package.swift" >&2; exit 1; }

echo "== add by name with same-named forks in the catalog (must not prompt)"
"$SPMX" add swift-collections --product Collections --dry-run < /dev/null

echo "== outdated (fresh lookup; the 5.8.0 pin must be reported as behind)"
OUTDATED="$("$SPMX" outdated --all --refresh < /dev/null)"
echo "$OUTDATED"
echo "$OUTDATED" | grep -Eq '^alamofire +5\.8\.0 .*behind' || {
    echo "FAIL: expected alamofire 5.8.0 to be reported as behind" >&2
    exit 1
}

echo "== why"
"$SPMX" why alamofire < /dev/null

echo "== remove"
"$SPMX" remove Alamofire < /dev/null
if grep -q "Alamofire" Package.swift; then
    echo "FAIL: Alamofire still in Package.swift" >&2
    exit 1
fi

echo "OK: first-run smoke test passed"
