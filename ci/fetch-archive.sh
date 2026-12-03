#!/bin/bash
set -euo pipefail

name=${1:?archive name required}
destination=${2:?output path required}
case "$name" in
    libtcd-2.2.7-r3.tar.xz) checksum=e1dde9aafb771eab57c676a99b4b79d61c6800990a0e72782bc20057a8a2d877 ;;
    xtide-2.16.tar.xz) checksum=ed9415340ae60de1d76fb15ef142798fe227195909c97b0b1a32456d1c9b0d3e ;;
    harmonics-dwf-20251228-free.tar.xz) checksum=7639d4bb8311a66d75e1de45c69c908c46b26b24c6a305c0050b6cc16933f980 ;;
    *) echo "Unsupported archive: $name" >&2; exit 1 ;;
esac
curl --fail --silent --show-error --location --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 120 \
    "https://flaterco.com/files/xtide/$name" --output "$destination"
printf '%s  %s\n' "$checksum" "$destination" | sha256sum --check
