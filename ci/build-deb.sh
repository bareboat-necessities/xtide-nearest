#!/bin/bash
set -euo pipefail

suite=${1:?Debian suite required}
arch=${2:?Debian architecture required}
export SOURCE_DATE_EPOCH=${3:?source commit timestamp required}
archive=${4:?source archive required}
output=${5:?artifact directory required}
export DEBIAN_FRONTEND=noninteractive
export DEB_BUILD_OPTIONS="${DEB_BUILD_OPTIONS:+$DEB_BUILD_OPTIONS }noautodbgsym parallel=2"

case "$suite" in
    bookworm) revision=deb12u1 ;;
    trixie) revision=deb13u1 ;;
    *) echo "Unsupported Debian suite: $suite" >&2; exit 1 ;;
esac
case "$arch" in
    amd64|arm64|armhf) ;;
    *) echo "Unsupported Debian architecture: $arch" >&2; exit 1 ;;
esac
. /etc/os-release
test "$ID" = debian
test "$VERSION_CODENAME" = "$suite"
test "$(dpkg --print-architecture)" = "$arch"
[[ "$SOURCE_DATE_EPOCH" =~ ^[0-9]+$ ]]

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/xtide-nearest"
tar -xf "$archive" -C "$work/xtide-nearest"
mkdir -p "$output"
output=$(realpath "$output")
cd "$work/xtide-nearest"

apt-get update
apt-get install -y --no-install-recommends build-essential ca-certificates curl dpkg-dev xz-utils
apt-get build-dep -y --no-install-recommends .

base_version=$(dpkg-parsechangelog -S Version)
upstream_version=${base_version%-*}
maintainer=$(dpkg-parsechangelog -S Maintainer)
stamp=$(date -u -d "@$SOURCE_DATE_EPOCH" +%Y%m%d%H%M)
build_date=$(LC_ALL=C date -u -R -d "@$SOURCE_DATE_EPOCH")
version="$base_version+$revision+$stamp"
dpkg --validate-version "$version"
dpkg --compare-versions "$version" gt 1.0.0-1

orig_stem="$work/xtide-nearest_$upstream_version.orig"
if [[ "$arch" = amd64 ]]; then
    # Bookworm and Trixie use different xz defaults; share one byte-identical source archive.
    (cd "$work" && XZ_OPT=--threads=1 tar --format=gnu --sort=name --mtime="@$SOURCE_DATE_EPOCH" \
        --numeric-owner --owner=0 --group=0 --exclude=xtide-nearest/debian \
        --transform="s,^xtide-nearest,xtide-nearest-$upstream_version," \
        -cJf "$orig_stem.tar.xz" xtide-nearest)
fi
bash ci/fetch-archive.sh libtcd-2.2.7-r3.tar.xz "$orig_stem-libtcd.tar.xz"
bash ci/fetch-archive.sh xtide-2.16.tar.xz "$orig_stem-xtide.tar.xz"
for component in libtcd xtide; do
    mkdir "$component"
    tar --no-same-owner -xf "$orig_stem-$component.tar.xz" --strip-components=1 -C "$component"
done

{
    printf 'xtide-nearest (%s) %s; urgency=medium\n\n' "$version" "$suite"
    printf '  * Build Debian packages from this source commit.\n\n'
    printf ' -- %s  %s\n\n' "$maintainer" "$build_date"
    cat debian/changelog
} > debian/changelog.release
mv debian/changelog.release debian/changelog

# Build one canonical Architecture: all source companion in each suite.
if [[ "$arch" = amd64 ]]; then
    (cd "$work" && dpkg-source -b xtide-nearest)
    source_files=("$work/xtide-nearest_$version.dsc" "$work/xtide-nearest_$version.debian.tar.xz"
                  "$orig_stem.tar.xz" "$orig_stem-libtcd.tar.xz" "$orig_stem-xtide.tar.xz")
    package="$work/source-package"
    install -d "$package/DEBIAN" "$package/usr/src/xtide-nearest" "$package/usr/share/doc/xtide-nearest-src"
    install -m 0644 "${source_files[@]}" "$package/usr/src/xtide-nearest/"
    install -m 0644 debian/copyright "$package/usr/share/doc/xtide-nearest-src/"
    gzip -n -9 < debian/changelog > "$package/usr/share/doc/xtide-nearest-src/changelog.gz"
    installed_size=$(du --apparent-size -sk "$package/usr" | cut -f 1)
    cat > "$package/DEBIAN/control" <<EOF
Package: xtide-nearest-src
Source: xtide-nearest
Version: $version
Architecture: all
Section: devel
Priority: optional
Installed-Size: $installed_size
Maintainer: $maintainer
Homepage: https://github.com/bareboat-necessities/xtide-nearest
Description: Debian source files for xtide-nearest
 This package installs the source description and archive under
 /usr/src/xtide-nearest/ for extraction with dpkg-source.
EOF
    (cd "$package" && find usr -type f -print0 | sort -z | xargs -0 md5sum > DEBIAN/md5sums)
    dpkg-deb --root-owner-group --build "$package" "$output/xtide-nearest-src_${version}_all.deb"
    install -m 0644 "${source_files[@]}" "$output/"
fi

dpkg-buildpackage --build=binary --no-sign
stem="$work/xtide-nearest_${version}_$arch"
install -m 0644 "$stem.deb" "$stem.buildinfo" "$stem.changes" "$output/"
