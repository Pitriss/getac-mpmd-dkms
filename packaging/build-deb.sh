#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
PACKAGE_DIR="$ROOT/packaging/getac-mpmd-dkms"
CONTROL="$PACKAGE_DIR/DEBIAN/control"
OUTPUT_DIR="${1:-$ROOT/dist}"

test -f "$CONTROL"
test -f "$PACKAGE_DIR/DEBIAN/postinst"
test -f "$PACKAGE_DIR/DEBIAN/prerm"
test -f "$PACKAGE_DIR/DEBIAN/postrm"
test -x "$PACKAGE_DIR/etc/init.d/getac-mpmd-keymap"

for script in \
    "$PACKAGE_DIR/DEBIAN/postinst" \
    "$PACKAGE_DIR/DEBIAN/prerm" \
    "$PACKAGE_DIR/DEBIAN/postrm" \
    "$PACKAGE_DIR/etc/init.d/getac-mpmd-keymap"
do
    sh -n "$script"
done

PACKAGE=$(sed -n 's/^Package: *//p' "$CONTROL")
VERSION=$(sed -n 's/^Version: *//p' "$CONTROL")
ARCH=$(sed -n 's/^Architecture: *//p' "$CONTROL")

test "$PACKAGE" = "getac-mpmd-dkms"
test "$ARCH" = "all"
test -n "$VERSION"

mkdir -p "$OUTPUT_DIR"
OUTPUT="$OUTPUT_DIR/${PACKAGE}_${VERSION}_${ARCH}.deb"

dpkg-deb --build --root-owner-group "$PACKAGE_DIR" "$OUTPUT"

test "$(dpkg-deb -f "$OUTPUT" Package)" = "$PACKAGE"
test "$(dpkg-deb -f "$OUTPUT" Version)" = "$VERSION"
test "$(dpkg-deb -f "$OUTPUT" Architecture)" = "$ARCH"

echo "Built and verified: $OUTPUT"
