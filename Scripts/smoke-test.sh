#!/bin/bash
#
# First-run smoke test. Creates a throwaway package and runs the commands a new
# user runs first. Needs network access, `swift`, `git`, and `python3`.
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

echo "== outdated (table output renders)"
"$SPMX" outdated --all --refresh < /dev/null

echo "== outdated --json (fresh lookup; assert on the parsed fields, not on the table layout)"
"$SPMX" outdated --all --refresh --json < /dev/null | python3 -c '
import json, sys

def fail(message):
    sys.exit("FAIL: " + message)

def key(version):
    core = version.split("-")[0].split("+")[0]
    return tuple(int(part) for part in core.split("."))

rows = json.load(sys.stdin)
row = next((r for r in rows if r["identity"] == "alamofire"), None)
if row is None:
    fail("alamofire is missing from outdated --json")
if row["current"] != "5.8.0":
    fail("expected current 5.8.0, got %s" % row["current"])
if row["status"] not in ("behindMinorPatch", "behindMajor"):
    fail("expected a behind status, got %s" % row["status"])
latest = row.get("latest")
if not latest or key(latest) <= key(row["current"]):
    fail("latest %s is not newer than current %s" % (latest, row["current"]))
print("ok: alamofire %s -> %s (%s)" % (row["current"], latest, row["status"]))
'

echo "== why"
"$SPMX" why alamofire < /dev/null

echo "== remove"
"$SPMX" remove Alamofire < /dev/null
if grep -q "Alamofire" Package.swift; then
    echo "FAIL: Alamofire still in Package.swift" >&2
    exit 1
fi

echo "OK: first-run smoke test passed"
