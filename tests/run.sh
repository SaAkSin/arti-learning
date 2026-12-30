#!/bin/sh
# Builds and runs the tests. They need only Free Pascal. Set FPC to the compiler.
# ONNX Runtime comes from scripts/pack-onnxruntime.sh, or ARTI_ONNXRUNTIME names it.
set -e
cd "$(dirname "$0")/.."
OUT=${OUT:-build/tests}
mkdir -p "$OUT"
"${FPC:-fpc}" -Mdelphi -Sh -vew -gl -gh -Cr -Co -Fusrc "-FU$OUT" "-FE$OUT" tests/LearningTests.dpr
HEAPTRC="log=$OUT/heap.log" "$OUT/LearningTests"
grep "^0 unfreed memory blocks" "$OUT/heap.log"

"${FPC:-fpc}" -Mdelphi -Sh -vew -gl -gh -Cr -Co -Fusrc "-FU$OUT" "-FE$OUT" tests/OnnxTests.dpr
rm -f "$OUT/onnx-heap.log"
HEAPTRC="log=$OUT/onnx-heap.log" ARTI_ONNXRUNTIME= "$OUT/OnnxTests" tests/models
case "$(uname -sm)" in
  "Darwin arm64") LIBRARY=macos-arm64/libonnxruntime.dylib ;;
  Darwin*) LIBRARY=macos-x64/libonnxruntime.dylib ;;
  *) LIBRARY=linux64/libonnxruntime.so ;;
esac
LIBRARY=${ARTI_ONNXRUNTIME:-$PWD/build/onnxruntime/$LIBRARY}
if [ -f "$LIBRARY" ]; then
  rm -f "$OUT/onnx-heap.log"
  HEAPTRC="log=$OUT/onnx-heap.log" ARTI_ONNXRUNTIME=$LIBRARY "$OUT/OnnxTests" tests/models
  grep "^0 unfreed memory blocks" "$OUT/onnx-heap.log"
else
  echo "Left out: ONNX Runtime is not there. scripts/pack-onnxruntime.sh gets it."
fi
