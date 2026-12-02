#!/usr/bin/env bash
# Checks that the `highlighted` facet can elaborate a module that runs native code from a plugin.
#
# Usage: ci/test-plugins.sh
#
# The test project is created in `.builds/plugins`, with the repository's Lean toolchain. Its library
# `Native` is precompiled, and declares a function with `@[extern]` whose only implementation is the
# library's native code. The module `Use` calls that function with `#eval`, so elaborating `Use`
# needs the plugin that Lake lists in the module's setup.

set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
project="$repo/.builds/plugins"

fail() {
  echo "::error title=Plugin test::$1" >&2
  exit 1
}

rm -rf "$project"
mkdir -p "$project/Native"
cp "$repo/lean-toolchain" "$project/"
cd "$project"

cat > lakefile.lean <<'LEAN'
import Lake
open Lake DSL
require subverso from "../.."
package proj
lean_lib Native where
  precompileModules := true
lean_lib Use
LEAN

cat > Native/Impl.lean <<'LEAN'
@[export subverso_test_native_double]
def doubleImpl (n : Nat) : Nat := 2 * n
LEAN

cat > Native.lean <<'LEAN'
import Native.Impl
@[extern "subverso_test_native_double"]
opaque double : Nat → Nat
LEAN

cat > Use.lean <<'LEAN'
import Native
#eval double 21
LEAN

echo "Building the project"
lake build Use

echo "Highlighting a module whose elaboration runs native code from a plugin"
lake build +Use:highlighted
json=.lake/build/highlighted/Use.json
[ -s "$json" ] || fail "Highlighted JSON for Use is missing"
if grep -q 'Could not find native implementation' "$json"; then
  fail "The extractor couldn't run the plugin's native code"
fi
grep -q '"text":"42"' "$json" || fail "The highlighted JSON for Use doesn't contain the result of the #eval"
echo "The plugin test passed"
