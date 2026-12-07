#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/addons25.sh"

if (($# != 3)) || [[ ! $1 =~ ^25\.12\.[0-9]+$ ]]; then
    echo 'Usage: build-maofan.sh <25.12.x> <release-tag-or-empty> <output-directory>' >&2
    exit 2
fi
version=$1
mkdir -p -- "$3"
out=$(cd -- "$3" && pwd)
if [[ -n $(ls -A "$out") ]]; then
    echo "MaoFan output directory must be empty: $out" >&2
    exit 2
fi
release=$(resolve_maofan_source "$2")
read -r tag commit <<< "$release"
printf 'Building MaoFan %s (%s) for ImmortalWrt %s\n' "$tag" "$commit" "$version"
# The upstream package Makefiles do not need the workflow API credential.
unset GH_TOKEN GITHUB_TOKEN

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
curl_get() { curl --fail --silent --show-error --location --retry 3 "$@"; }
sdk_url=https://downloads.immortalwrt.org/releases/$version/targets/rockchip/armv8
prefix=immortalwrt-sdk-$version-rockchip-armv8_
curl_get "$sdk_url/sha256sums" -o "$work/sha256sums"
mapfile -t entries < <(awk -v prefix="$prefix" '{file=$2; sub(/^\*/, "", file); if (index(file,prefix)==1 && file ~ /\.Linux-x86_64\.tar\.zst$/) print $1, file}' "$work/sha256sums")
if ((${#entries[@]} != 1)); then
    echo "Expected one matching official SDK for $version" >&2
    exit 1
fi
read -r checksum sdk_file <<< "${entries[0]}"
[[ $checksum =~ ^[0-9a-f]{64}$ && $sdk_file =~ ^[A-Za-z0-9._-]+$ ]]
curl_get "$sdk_url/$sdk_file" -o "$work/$sdk_file"
(cd "$work" && printf '%s  %s\n' "$checksum" "$sdk_file" | sha256sum -c -)
mkdir -p "$work/sdk" "$work/source"
tar -xf "$work/$sdk_file" -C "$work/sdk" --strip-components=1
curl_get "https://codeload.github.com/huladabang/luci-theme-maofan/tar.gz/$commit" -o "$work/maofan.tar.gz"
tar -xzf "$work/maofan.tar.gz" -C "$work/source" --strip-components=1

cd "$work/sdk"
mkdir -p package/maofan
for pkg in "${MAOFAN_PACKAGES[@]}"; do
    if [[ ! -f $work/source/packages/$pkg/Makefile ]]; then
        echo "MaoFan release $tag is missing a source component: $pkg" >&2
        exit 1
    fi
    cp -r -- "$work/source/packages/$pkg" package/maofan/
done
./scripts/feeds update -a
./scripts/feeds install luci-base rpcd ucode ucode-mod-fs ucode-mod-ubus ucode-mod-uci
for pkg in "${MAOFAN_PACKAGES[@]}"; do
    printf 'CONFIG_PACKAGE_%s=m\n' "$pkg"
done >> .config
make defconfig
for pkg in "${MAOFAN_PACKAGES[@]}"; do
    make -j2 "package/maofan/$pkg/compile" V=s
done
collect_maofan_packages bin "$out"

# The index lives outside ImageBuilder's regenerating local packages/ directory.
# Only its public key leaves this build step.
umask 077
openssl ecparam -name prime256v1 -genkey -noout -out "$work/maofan-private.pem"
openssl ec -in "$work/maofan-private.pem" -pubout -out "$out/maofan-public.pem"
umask 022
chmod 0644 "$out/maofan-public.pem"
staging_dir/host/bin/apk mkndx --allow-untrusted --sign "$work/maofan-private.pem" \
    --output "$out/packages.adb" "$out/"*.apk
test -s "$out/packages.adb"
{
    printf 'ImmortalWrt: %s\nMaoFan release: %s\nMaoFan commit: %s\nSDK SHA256: %s\n' "$version" "$tag" "$commit" "$checksum"
    sha256sum "$out/"*.apk | while read -r hash file; do printf '%s  %s\n' "$hash" "${file##*/}"; done
} > "$out/maofan-build.txt"
