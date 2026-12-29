#!/bin/sh
# Builds and runs the tests. They need only Free Pascal. Set FPC to the compiler.
set -e
cd "$(dirname "$0")/.."
OUT=${OUT:-build/tests}
mkdir -p "$OUT"
"${FPC:-fpc}" -Mdelphi -Sh -vew -gl -gh -Cr -Co -Fusrc "-FU$OUT" "-FE$OUT" tests/LearningTests.dpr
HEAPTRC="log=$OUT/heap.log" "$OUT/LearningTests"
grep "^0 unfreed memory blocks" "$OUT/heap.log"
