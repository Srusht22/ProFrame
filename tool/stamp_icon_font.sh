#!/usr/bin/env bash
# Gives the icon font of a web build a name of its own contents.
#
# Flutter cuts the icon font down to the icons this version uses, and always
# calls the file by the same name. A phone keeps fonts for a day and more
# (vercel.json), so after an update it went on using the last version's font,
# and an icon that was new in this one was simply not there: the three lines
# of the button to a customer's other designs could not be seen at all.
# Named after what is in it, a changed font is a different file and is always
# fetched, and an unchanged one is still kept.
#
#   bash tool/stamp_icon_font.sh build/web
set -euo pipefail

WEB="${1:-build/web}"
MANIFEST="$WEB/assets/FontManifest.json"
NAME="MaterialIcons-Regular"
FONT="$WEB/assets/fonts/$NAME.otf"

[ -f "$FONT" ] || { echo "No icon font at $FONT" >&2; exit 1; }
STAMP="$(sha256sum "$FONT" | cut -c1-12)"
grep -q "fonts/$NAME.otf" "$MANIFEST" || {
  echo "The icon font is not in $MANIFEST" >&2
  exit 1
}
sed -i "s#fonts/$NAME\.otf#fonts/$NAME.$STAMP.otf#g" "$MANIFEST"
mv "$FONT" "$WEB/assets/fonts/$NAME.$STAMP.otf"
echo "Icon font: $NAME.$STAMP.otf"
