#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-run}"
config="${CONFIGURATION:-debug}"
app="$PWD/dist/DockFocus.app"
contents="$app/Contents"
case "$mode" in
  run|--verify|--debug|--logs|--telemetry|--build) ;;
  *) echo "usage: $0 [--build|--verify|--logs|--telemetry|--debug]" >&2; exit 2 ;;
esac
swift build -c "$config" --product DockFocus
bin="$(swift build -c "$config" --show-bin-path)/DockFocus"
if [[ "$mode" != --build ]]; then
    pkill -x DockFocus || true
fi
mkdir -p "$contents/MacOS" "$contents/Resources"
install -m 755 "$bin" "$contents/MacOS/DockFocus"
cp Resources/Info.plist "$contents/Info.plist"
cp Resources/DockFocus.icns "$contents/Resources/"
cp -R Resources/*.lproj "$contents/Resources/"
codesign --force --sign "${CODE_SIGN_IDENTITY:--}" --timestamp=none "$app"
codesign --verify --strict "$app"
case "$mode" in
  --build) echo "$app"; exit ;;
  --debug) exec lldb -- "$contents/MacOS/DockFocus" ;;
esac
/usr/bin/open -n "$app"
case "$mode" in
  --verify) sleep 1; pgrep -x DockFocus ;;
  --logs) /usr/bin/log stream --style compact --info --predicate 'process == "DockFocus"' ;;
  --telemetry) /usr/bin/log stream --style compact --info --predicate 'subsystem == "com.ofilippov.DockFocus"' ;;
esac
