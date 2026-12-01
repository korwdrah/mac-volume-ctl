#!/usr/bin/env bash
# Builds the AppVolume executable with SwiftPM, assembles build/AppVolume.app
# around it and signs the bundle ad hoc.
set -euo pipefail

cd "$(dirname "$0")/.."

configuration=debug
while [ $# -gt 0 ]; do
  case "$1" in
    -c|--configuration)
      [ $# -ge 2 ] || { echo "usage: $0 [-c debug|release]" >&2; exit 2; }
      configuration="$2"
      shift 2
      ;;
    *)
      echo "usage: $0 [-c debug|release]" >&2
      exit 2
      ;;
  esac
done

swift build --arch arm64 --configuration "$configuration"
bin_path=$(swift build --arch arm64 --configuration "$configuration" --show-bin-path)

app="build/AppVolume.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin_path/AppVolume" "$app/Contents/MacOS/AppVolume"
cp AppVolume/Info.plist "$app/Contents/Info.plist"

codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "built $app"
