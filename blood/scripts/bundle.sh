#!/usr/bin/env bash
# Builds awaaz.desk into Awaaz-Blood.app, signed ad hoc, on GitHub's Mac.
#   blood/scripts/bundle.sh OUT_FOLDER [blood build options, such as --opt 3]
# Its bundle identifier is not the Swift app's: macOS keeps one grant, one settings domain and one Dock place for each.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "bundle.sh runs on GitHub's runners only" >&2; exit 2; }
[ $# -ge 1 ] || { echo "usage: bundle.sh OUT_FOLDER [blood build options]" >&2; exit 64; }
mkdir -p "$1"
out="$(cd "$1" && pwd)"
shift

resources="$here/../Resources"
name="Awaaz-Blood"
# awaaz.desk's BUNDLE_ID.
bundle_id="com.razah.awaaz.blood"
app="$out/$name.app"
contents="$app/Contents"

rm -rf "$app"
mkdir -p "$contents/MacOS" "$contents/Helpers" "$contents/Resources"
(cd "$here" && blood build awaaz.desk.main "$@" -o "$contents/MacOS/$name")
# It finds the app's socket by the bundle identifier in the Info.plist above it (awaaz.remote.socket_path_beside).
(cd "$here" && blood build awaaz.command.main "$@" -o "$contents/Helpers/awaaz")

version="${AWAAZ_VERSION:-0.1.0}"
sed -e "s/__EXECUTABLE__/$name/g" -e "s/__BUNDLE_ID__/$bundle_id/g" -e "s/__NAME__/$name/g" \
  -e "s/__VERSION__/$version/g" -e "s/__BUILD__/${GITHUB_RUN_NUMBER:-1}/g" "$resources/Info.plist" > "$contents/Info.plist"
if grep -n '__[A-Z_]*__' "$contents/Info.plist"; then
  echo "Info.plist has a placeholder this script does not fill" >&2
  exit 1
fi
plutil -lint "$contents/Info.plist"
[ "$(plutil -extract LSUIElement raw "$contents/Info.plist")" = true ]
plutil -extract NSMicrophoneUsageDescription raw "$contents/Info.plist" > /dev/null
cp "$resources/Icons/Awaaz Dev.icns" "$contents/Resources/AppIcon.icns"
# Without them the lines of a meeting stay unsorted.
if [ -d "$resources/Models/speaker-diarization" ]; then
  mkdir -p "$contents/Resources/Models"
  cp -R "$resources/Models/speaker-diarization" "$contents/Resources/Models/"
fi

codesign --force --sign - --identifier "$bundle_id.command" --timestamp=none "$contents/Helpers/awaaz"
codesign --force --sign - --identifier "$bundle_id" --timestamp=none "$app"
codesign --verify --strict --verbose=1 "$app"
# In /tmp, since a socket path may have 104 bytes. With no app open it must find this app's socket path by itself and say that nobody answers there (3), not that it has none (2).
status=0
HOME="$(mktemp -d /tmp/home.XXXXXX)" "$contents/Helpers/awaaz" status || status=$?
[ "$status" -eq 3 ] || { echo "the awaaz command left with $status" >&2; exit 1; }
du -sh "$app"
echo "$app"
