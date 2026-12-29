#!/bin/bash
set -euo pipefail

DEB="${1:?Usage: test-install.sh package.deb}"

# Refuse to modify a real host.
if [ "${GETAC_MPMD_CI_SANDBOX:-}" != "1" ] || [ ! -f /.dockerenv ]; then
    echo "ERROR: This test must run inside the designated CI container." >&2
    exit 1
fi

. /etc/os-release
if [ "$ID" != "debian" ] || [ "$VERSION_ID" != "13" ]; then
    echo "ERROR: Expected Debian 13." >&2
    exit 1
fi

test -f "$DEB"
test "$(id -u)" -eq 0

PACKAGE=$(dpkg-deb -f "$DEB" Package)
VERSION=$(dpkg-deb -f "$DEB" Version)
MODULE="getac-mpmd"

test "$PACKAGE" = "getac-mpmd-dkms"

STATE="/tmp/dkms-mock"
LOG="/tmp/setkeycodes-mock.log"

rm -rf "$STATE" "$LOG"
mkdir -p "$STATE"

# Mock DKMS inside the disposable CI container.
cat > /usr/sbin/dkms <<'MOCK'
#!/bin/sh
set -eu

COMMAND=$1
shift

MODULE=
VERSION=

while [ "$#" -gt 0 ]; do
    case "$1" in
        -m) MODULE=$2; shift 2 ;;
        -v) VERSION=$2; shift 2 ;;
        *) shift ;;
    esac
done

TREE="/var/lib/dkms/$MODULE/$VERSION"
STATE="/tmp/dkms-mock/$MODULE/$VERSION"

case "$COMMAND" in
    add)
        mkdir -p "$TREE" "$STATE"
        ln -sfn "/usr/src/$MODULE-$VERSION" "$TREE/source"
        ;;
    status)
        if [ -f "$STATE/installed" ]; then
            echo "$MODULE/$VERSION, $(uname -r), x86_64: installed"
        elif [ -f "$STATE/built" ]; then
            echo "$MODULE/$VERSION, $(uname -r), x86_64: built"
        fi
        ;;
    build)
        mkdir -p "$STATE"
        touch "$STATE/built"
        ;;
    install)
        mkdir -p "$STATE"
        touch "$STATE/installed"
        ;;
    remove)
        rm -rf "$TREE" "$STATE"
        ;;
    *)
        echo "Unexpected DKMS command: $COMMAND" >&2
        exit 1
        ;;
esac
MOCK

chmod +x /usr/sbin/dkms

# Mock keyboard mapping inside the disposable CI container.
cat > /usr/bin/setkeycodes <<'MOCK'
#!/bin/sh
printf '%s\n' "$*" >> /tmp/setkeycodes-mock.log
MOCK

chmod +x /usr/bin/setkeycodes

echo "=== PREPARE LEGACY 0.1.2 ==="

LEGACY_ROOT=$(mktemp -d)
LEGACY_DEB="$LEGACY_ROOT/getac-mpmd-dkms_0.1.2_all.deb"

mkdir -p "$LEGACY_ROOT/DEBIAN"
mkdir -p "$LEGACY_ROOT/usr/src"

cat > "$LEGACY_ROOT/DEBIAN/control" <<'CONTROL'
Package: getac-mpmd-dkms
Version: 0.1.2
Architecture: all
Maintainer: CI Test
Description: Synthetic legacy package for upgrade testing
CONTROL

dpkg-deb --build "$LEGACY_ROOT" "$LEGACY_DEB" >/dev/null

echo "=== INSTALL LEGACY PACKAGE ==="
dpkg -i "$LEGACY_DEB"

mkdir -p /usr/src/getac-mpmd-0.1.2
dkms add -m getac-mpmd -v 0.1.2

# Simulate the old package source being removed while its DKMS
# registration still contains a dangling source symlink.
rm -rf /usr/src/getac-mpmd-0.1.2
test -L "/var/lib/dkms/$MODULE/0.1.2/source"
test ! -e "/var/lib/dkms/$MODULE/0.1.2/source"

echo "=== UPGRADE TO CURRENT PACKAGE ==="
dpkg -i "$DEB"

test -L "/var/lib/dkms/$MODULE/$VERSION/source"
test -f "$STATE/$MODULE/$VERSION/installed"
test ! -e "/var/lib/dkms/$MODULE/0.1.2"
test -n "$(find /etc/rc2.d -name 'S??getac-mpmd-keymap' -print -quit)"
grep -Fxq '98 149' "$LOG"

echo "Upgrade checks passed."

echo "=== REMOVE PACKAGE ==="
dpkg -r "$PACKAGE"

test ! -e "/var/lib/dkms/$MODULE/$VERSION"

if find /etc/rc*.d -name '*getac-mpmd-keymap' -print -quit | grep -q .; then
    echo "SysV startup links remain after removal." >&2
    exit 1
fi

echo "Removal checks passed."

echo "=== FRESH INSTALL ==="
dpkg -i "$DEB"

test -L "/var/lib/dkms/$MODULE/$VERSION/source"
test -f "$STATE/$MODULE/$VERSION/installed"
grep -Fxq '98 149' "$LOG"

echo "Fresh installation checks passed."

echo "=== FINAL REMOVE ==="
dpkg -r "$PACKAGE"

test ! -e "/var/lib/dkms/$MODULE/$VERSION"

if find /etc/rc*.d -name '*getac-mpmd-keymap' -print -quit | grep -q .; then
    echo "SysV startup links remain after final removal." >&2
    exit 1
fi

rm -rf "$LEGACY_ROOT"

echo "Final removal checks passed."
echo "Debian package lifecycle test passed."
