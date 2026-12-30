#!/bin/sh
# Makes the archives with ONNX Runtime for arti.json out of the official packages on nuget.org:
# build/onnxruntime/<platform>.tar.gz, next to a directory with the same files.
# Usage: scripts/pack-onnxruntime.sh [<platform>...]
# Needs curl and unzip. Nothing that is downloaded is run. When these files change, change
# arti.json too: GitHub then makes the release (.github/workflows/libraries.yml).
set -e
cd "$(dirname "$0")/.."
OUT=build/onnxruntime
# The newest version, and the last one with a library for Macs with an Intel processor
NEW=1.32.0
NEW_SUM=a9150bc2992cbbb6722070da9910e1ffa989a8bfc67bdd5bb8e745ca755641db
OLD=1.23.2
OLD_SUM=25fe172f7fcdf34f2b5b02c8b997f6b88abc282956849d4af4335af23d0c4e4a

sum() {
  if command -v sha256sum > /dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d ' ' -f 1
}

[ $# -gt 0 ] || set -- macos-arm64 macos-x64 linux64 win64
mkdir -p "$OUT"
for PLATFORM in "$@"; do
  VERSION=$NEW SUM=$NEW_SUM
  case $PLATFORM in
    macos-arm64) FILE=osx-arm64/native/libonnxruntime.dylib ;;
    macos-x64) FILE=osx-x64/native/libonnxruntime.dylib VERSION=$OLD SUM=$OLD_SUM ;;
    linux64) FILE=linux-x64/native/libonnxruntime.so ;;
    win64) FILE=win-x64/native/onnxruntime.dll ;;
    *) echo "$PLATFORM is not a platform." >&2; exit 2 ;;
  esac
  PACKAGE=$OUT/onnxruntime-$VERSION.nupkg
  if [ ! -f "$PACKAGE" ]; then
    echo "Getting ONNX Runtime $VERSION..."
    curl -fsSL --proto =https -o "$PACKAGE.new" \
      "https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/$VERSION/microsoft.ml.onnxruntime.$VERSION.nupkg"
    mv "$PACKAGE.new" "$PACKAGE"
  fi
  if [ "$(sum "$PACKAGE")" != "$SUM" ]; then
    echo "$PACKAGE is not the file that was expected. Delete it and try again." >&2
    exit 1
  fi
  rm -rf "${OUT:?}/$PLATFORM"
  mkdir "$OUT/$PLATFORM"
  unzip -q -j "$PACKAGE" "runtimes/$FILE" LICENSE ThirdPartyNotices.txt -d "$OUT/$PLATFORM"
  # As "arti library pack" does it. The hash is that of the files and not of the archive.
  chmod 644 "$OUT/$PLATFORM"/*
  echo "$PLATFORM: ONNX Runtime $VERSION"
  (
    cd "$OUT/$PLATFORM"
    LC_ALL=C
    export LC_ALL
    COPYFILE_DISABLE=1 tar --format ustar -czf "../$PLATFORM.tar.gz" -- *
    for NAME in *; do
      echo "$(sum "$NAME")  $NAME"
    done > ../files.txt
  )
  echo "\"hash\": \"sha256:$(sum "$OUT/files.txt")\""
  rm "$OUT/files.txt"
done
