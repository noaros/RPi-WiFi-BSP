#!/bin/bash
# Publish a RAUC bundle on the update server's folder, for rpi-ap-updater.
#
# Usage: scripts/publish-update.sh BUNDLE DIR
#
# Reads the bundle's version and compatible with the build's own rauc (from
# the rpi-ap-bundle recipe's native sysroot), without checking the signature:
# that is the Pi's job, and the tests publish wrongly signed bundles on
# purpose. Copies the bundle to DIR as rpi-ap-bundle-VERSION.raucb, then
# rewrites DIR/COMPATIBLE.latest to "VERSION rpi-ap-bundle-VERSION.raucb"
# (written to a temporary file and renamed, so the Pi never reads half a
# line). Run from the top of the repo, after a build.

set -euo pipefail
bundle=$1
dir=$2

sysroot=build/tmp/work/rpi4_ap-poky-linux/rpi-ap-bundle/1.0/recipe-sysroot-native
uninative=build/tmp/sysroots-uninative/x86_64-linux/lib
rauc() {
    "$uninative/ld-linux-x86-64.so.2" --library-path "$sysroot/usr/lib:$sysroot/lib:$uninative" \
        "$sysroot/usr/bin/rauc" "$@"
}

info=$(rauc info --no-verify "$bundle" 2> /dev/null)
version=$(echo "$info" | sed -n "s/^Version: *'\(.*\)'$/\1/p")
compatible=$(echo "$info" | sed -n "s/^Compatible: *'\(.*\)'$/\1/p")
if [ -z "$version" ] || [ -z "$compatible" ]; then
    echo "$bundle: no version or compatible in its manifest" >&2
    exit 1
fi

mkdir -p "$dir"
name=rpi-ap-bundle-$version.raucb
cp "$bundle" "$dir/$name"
echo "$version $name" > "$dir/$compatible.latest.tmp"
mv "$dir/$compatible.latest.tmp" "$dir/$compatible.latest"
echo "published $version for $compatible: $dir/$name"
