#!/bin/bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

suite=${1:?Debian suite required}
arch=${2:?Debian architecture required}
directory=$(realpath "${3:?artifact directory required}")
. /etc/os-release
test "$ID" = debian
test "$VERSION_CODENAME" = "$suite"
test "$(dpkg --print-architecture)" = "$arch"

shopt -s nullglob
packages=("$directory"/xtide-nearest_*_"$arch".deb)
test "${#packages[@]}" -eq 1
runtime=${packages[0]}
test "$(dpkg-deb -f "$runtime" Package)" = xtide-nearest
test "$(dpkg-deb -f "$runtime" Architecture)" = "$arch"
version=$(dpkg-deb -f "$runtime" Version)

apt-get update
apt-get install -y --no-install-recommends "$runtime" ca-certificates curl xz-utils
installed_version=$(dpkg-query -W -f='${Version}' xtide-nearest)
test "$installed_version" = "$version"
test -x /usr/lib/xtide-nearest/tide
xtide-nearest --help > /dev/null

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export XDG_CACHE_HOME="$work/cache"
bash "$(dirname "$0")/fetch-archive.sh" harmonics-dwf-20251228-free.tar.xz "$work/harmonics.tar.xz"
tar --no-same-owner -xf "$work/harmonics.tar.xz" -C "$work"
data="$work/harmonics-dwf-20251228/harmonics-dwf-20251228-free.tcd"
test -s "$data"

# Exercise station lookup and live prediction with the packaged tide command.
xtide-nearest --lat 40.7000 --lon -74.0120 --tcd "$data" \
    nearest --no-current --top 1 > "$work/station"
grep -F 'The Battery' "$work/station"
xtide-nearest --lat 40.7000 --lon -74.0120 --tcd "$data" \
    predict --kind tide --begin '2026-01-22 00:00' --end '2026-01-22 00:30' \
    --step 00:10 > "$work/predictions.csv"
test "$(grep -Ec '^"?The Battery.*,[0-9][0-9]*,' "$work/predictions.csv")" -eq 3

if [[ "$arch" = amd64 ]]; then
    source_package="$directory/xtide-nearest-src_${version}_all.deb"
    apt-get install -y --no-install-recommends dpkg-dev "$source_package"
    test "$(dpkg-query -W -f='${Architecture} ${Version}' xtide-nearest-src)" = "all $version"
    source_dir=/usr/src/xtide-nearest
    upstream_version=${version%-*}
    for file in "xtide-nearest_$version.dsc" "xtide-nearest_$version.debian.tar.xz" \
            "xtide-nearest_$upstream_version.orig.tar.xz" "xtide-nearest_$upstream_version.orig-libtcd.tar.xz" \
            "xtide-nearest_$upstream_version.orig-xtide.tar.xz"; do
        cmp "$source_dir/$file" "$directory/$file"
    done
    dpkg-source --require-strong-checksums -x "$source_dir/xtide-nearest_$version.dsc" "$work/source"
    test -s "$work/source/src/xtide_nearest_cli.cpp"
    test -s "$work/source/libtcd/configure"
    test -s "$work/source/xtide/tide.cc"
    test "$(dpkg-parsechangelog -l "$work/source/debian/changelog" -S Version)" = "$version"
fi
