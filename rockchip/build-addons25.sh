#!/usr/bin/env bash
set -euo pipefail
script_dir=$(cd -- "$(dirname "$0")" && pwd)
source "$script_dir/addons25.sh"

if (($# != 4)) || [[ ! $1 =~ ^25\.12\.[0-9]+$ ]]; then
    echo 'Usage: build-addons25.sh <25.12.x> <maofan-tag-or-empty> <profile> <output-directory>' >&2
    exit 2
fi
version=$1
mkdir -p -- "$4"
out=$(cd -- "$4" && pwd)
if [[ -n $(ls -A "$out") ]]; then
    echo "Add-on output directory must be empty: $out" >&2
    exit 2
fi

maofan=no
if [[ $3 == friendlyarm_nanopi-r5c ]]; then
    maofan=yes
    release=$(resolve_maofan_source "$2")
    read -r tag commit <<< "$release"
    printf 'Building MaoFan %s (%s) for ImmortalWrt %s\n' "$tag" "$commit" "$version"
fi
release=$(resolve_proxy_asset nikkinikki-org/OpenWrt-nikki "nikki_aarch64_generic-openwrt-${version%.*}.tar.gz")
read -r nikki_tag nikki_file nikki_digest nikki_url <<< "$release"
release=$(resolve_proxy_asset MetaCubeX/mihomo 'mihomo-linux-arm64-@TAG@.gz')
read -r mihomo_tag mihomo_file mihomo_digest mihomo_url <<< "$release"
printf 'Official stable releases: Nikki %s; Mihomo %s\n' "$nikki_tag" "$mihomo_tag"
# Do not pass the workflow API token to upstream package build scripts.
unset GH_TOKEN GITHUB_TOKEN

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
curl_get() { curl --fail --silent --show-error --location --retry 3 "$@"; }
verify_download() { (cd "$work" && printf '%s  %s\n' "${1#sha256:}" "$2" | sha256sum -c -); }

curl_get "$nikki_url" -o "$work/$nikki_file"
verify_download "$nikki_digest" "$nikki_file"
extract_nikki_packages "$work/$nikki_file" "$out"
curl_get "$mihomo_url" -o "$work/$mihomo_file"
verify_download "$mihomo_digest" "$mihomo_file"
gzip -dc "$work/$mihomo_file" > "$work/mihomo"
if ! LC_ALL=C readelf -h "$work/mihomo" | grep -qE 'Machine:[[:space:]]+AArch64'; then
    echo 'Official Mihomo download is not a Linux arm64 ELF executable' >&2
    exit 1
fi
if LC_ALL=C readelf -l "$work/mihomo" | grep -q '[[:space:]]INTERP[[:space:]]'; then
    echo 'Official Mihomo download requires a dynamic loader; expected a static binary' >&2
    exit 1
fi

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
verify_download "$checksum" "$sdk_file"
mkdir -p "$work/sdk"
tar -xf "$work/$sdk_file" -C "$work/sdk" --strip-components=1
cd "$work/sdk"

mkdir -p package/firmware-mihomo
cp -- "$script_dir/mihomo/Makefile" package/firmware-mihomo/
install -m 0755 "$work/mihomo" package/firmware-mihomo/mihomo
printf '%s\n' "${mihomo_tag#v}" > package/firmware-mihomo/version
printf 'CONFIG_PACKAGE_mihomo=m\n' >> .config

if [[ $maofan == yes ]]; then
    mkdir -p "$work/source" package/maofan
    curl_get "https://codeload.github.com/huladabang/luci-theme-maofan/tar.gz/$commit" -o "$work/maofan.tar.gz"
    tar -xzf "$work/maofan.tar.gz" -C "$work/source" --strip-components=1
    for pkg in "${MAOFAN_PACKAGES[@]}"; do
        if [[ ! -f $work/source/packages/$pkg/Makefile ]]; then
            echo "MaoFan release $tag is missing a source component: $pkg" >&2
            exit 1
        fi
        cp -r -- "$work/source/packages/$pkg" package/maofan/
        printf 'CONFIG_PACKAGE_%s=m\n' "$pkg" >> .config
    done
fi
./scripts/feeds update -a
if [[ $maofan == yes ]]; then
    ./scripts/feeds install luci-base rpcd ucode ucode-mod-fs ucode-mod-ubus ucode-mod-uci
fi
make defconfig
make -j2 package/firmware-mihomo/compile V=s
mapfile -d '' -t mihomo_apks < <(find bin -type f -name "mihomo-${mihomo_tag#v}-r1.apk" -print0)
if ((${#mihomo_apks[@]} != 1)); then
    echo "Expected one standalone Mihomo APK for $mihomo_tag" >&2
    exit 1
fi
cp -- "${mihomo_apks[0]}" "$out/"
if [[ $maofan == yes ]]; then
    for pkg in "${MAOFAN_PACKAGES[@]}"; do
        make -j2 "package/maofan/$pkg/compile" V=s
    done
    collect_maofan_packages bin "$out"
    {
        printf 'ImmortalWrt: %s\nMaoFan release: %s\nMaoFan commit: %s\nSDK SHA256: %s\n' "$version" "$tag" "$commit" "$checksum"
        for pkg in "${MAOFAN_PACKAGES[@]}"; do
            (cd "$out" && sha256sum -- "$pkg-"[0-9]*.apk)
        done
    } > "$out/maofan-build.txt"
fi

shopt -s nullglob
for pkg in "${PROXY_PACKAGES[@]}"; do
    matches=("$out/$pkg-"[0-9]*.apk)
    if ((${#matches[@]} != 1)); then
        echo "Expected exactly one APK for $pkg" >&2
        exit 1
    fi
    filename=${matches[0]##*/}
    pkg_version=${filename#"$pkg-"}
    pkg_version=${pkg_version%.apk}
    if [[ $pkg == luci-app-nikki && $pkg_version != "${nikki_tag#v}-r"[0-9]* ]]; then
        echo "Nikki UI package version does not match $nikki_tag: $filename" >&2
        exit 1
    fi
    printf '%s - %s\n' "$pkg" "$pkg_version"
done > "$out/proxy-versions.manifest"
{
    printf 'ImmortalWrt: %s\nNikki release: %s\nNikki asset: %s (%s)\n' "$version" "$nikki_tag" "$nikki_file" "$nikki_digest"
    printf 'Mihomo release: %s\nMihomo asset: %s (%s)\n' "$mihomo_tag" "$mihomo_file" "$mihomo_digest"
    awk 'NF {print}' "$out/proxy-versions.manifest"
} > "$out/proxy-build.txt"

# An external index avoids ImageBuilder's regenerating local packages/ directory.
umask 077
openssl ecparam -name prime256v1 -genkey -noout -out "$work/addon-private.pem"
openssl ec -in "$work/addon-private.pem" -pubout -out "$out/addon-public.pem"
umask 022
chmod 0644 "$out/addon-public.pem"
staging_dir/host/bin/apk mkndx --allow-untrusted --sign "$work/addon-private.pem" \
    --output "$out/packages.adb" "$out/"*.apk
test -s "$out/packages.adb"
