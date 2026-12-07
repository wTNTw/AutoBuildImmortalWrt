#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
workflow=.github/workflows/build-rockchip-25.12.x.yml
awk '/name: Upload ImmortWrt as release assets/{getline; guarded=($0 ~ /github\.ref == .refs\/heads\/master./)} END{exit !guarded}' "$workflow" \
    || fail 'the Release step must be restricted to master'
grep -q 'actions/upload-artifact@' "$workflow" || fail 'CI must provide a test artifact'

source rockchip/addons25.sh
[[ ${R5C_RESTORE_PACKAGES[*]:-} == *kmod-nft-queue* ]] || fail 'R5C must restore NFQUEUE packages'
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Mock only external HTTP responses; exercise validation of real release selection.
gh() {
    [[ $1 == api ]] || return 1
    case $2 in
        repos/MetaCubeX/mihomo/releases/latest) printf '%s\n' "${MOCK_ASSET:-}" ;;
        */releases/latest) printf '%s\n' 'v1.2.0' ;;
        */releases/tags/v1.1.0) printf '%s\n' 'v1.1.0' ;;
        */releases/tags/v2.0.0-rc1) return 1 ;;
        */commits/v1.2.0) printf '%s\n' '54b7452b9f5504b0c0c1da9eca0a9a531c43539a' ;;
        */commits/v1.1.0) printf '%s\n' '1111111111111111111111111111111111111111' ;;
        *) return 1 ;;
    esac
}
[[ $(resolve_maofan_source '') == 'v1.2.0 54b7452b9f5504b0c0c1da9eca0a9a531c43539a' ]] \
    || fail 'latest formal release was not resolved'
[[ $(resolve_maofan_source 'v1.1.0') == 'v1.1.0 1111111111111111111111111111111111111111' ]] \
    || fail 'manual version was not resolved'
if resolve_maofan_source 'v2.0.0-rc1' 2>/dev/null || resolve_maofan_source '../test' 2>/dev/null; then
    fail 'non-release or invalid input was accepted'
fi

mkdir -p "$work/empty" "$work/bundle" "$work/sdk/base"
if collect_maofan_packages "$work/empty" "$work/bundle" 2>/dev/null; then
    fail 'an empty SDK output must fail'
fi
for pkg in "${MAOFAN_PACKAGES[@]}"; do
    printf 'ADBd\0' > "$work/sdk/base/$pkg-1.2.0-r1.apk"
done
collect_maofan_packages "$work/sdk" "$work/bundle"
for pkg in "${MAOFAN_PACKAGES[@]}"; do
    [[ -f "$work/bundle/$pkg-1.2.0-r1.apk" ]] || fail "package not copied: $pkg"
done
printf 'ADBd\0' > "$work/sdk/base/luci-app-maofan-1.2.0-r2.apk"
if collect_maofan_packages "$work/sdk" "$work/bundle" 2>/dev/null; then
    fail 'ambiguous package versions must fail'
fi

for pkg in "${MAOFAN_PACKAGES[@]}" "${ISTORE_ENHANCE_PACKAGES[@]}"; do
    printf '%s - 1.2.0-r1\n' "$pkg"
done > "$work/image.manifest"
verify_addon_manifest "$work/image.manifest" yes yes
printf '%s\n' 'luci-app-maofan-extra - 1.2.0-r1' >> "$work/image.manifest"
grep -v '^luci-app-maofan ' "$work/image.manifest" > "$work/partial.manifest"
if verify_addon_manifest "$work/partial.manifest" yes yes 2>/dev/null; then
    fail 'manifest must match exact names and reject missing MaoFan packages'
fi
verify_addon_manifest "$work/partial.manifest" no yes

printf -v digest '%064d' 0
valid="v1.19.34 mihomo-linux-arm64-v1.19.34.gz sha256:$digest https://github.com/MetaCubeX/mihomo/releases/download/v1.19.34/mihomo-linux-arm64-v1.19.34.gz"
MOCK_ASSET=${valid// /$'\t'}
[[ $(resolve_proxy_asset MetaCubeX/mihomo 'mihomo-linux-arm64-@TAG@.gz') == "$valid" ]] || fail 'stable arm64 release asset must resolve exactly'
MOCK_ASSET=${MOCK_ASSET/arm64/amd64}
if resolve_proxy_asset MetaCubeX/mihomo 'mihomo-linux-arm64-@TAG@.gz' >/dev/null 2>&1; then
    fail 'the wrong architecture must be rejected'
fi
MOCK_ASSET=${valid// /$'\t'}
MOCK_ASSET=${MOCK_ASSET/sha256:$digest/}
if resolve_proxy_asset MetaCubeX/mihomo 'mihomo-linux-arm64-@TAG@.gz' >/dev/null 2>&1; then
    fail 'a missing digest must fail'
fi

mkdir -p "$work/release" "$work/proxy"
for pkg in nikki luci-app-nikki luci-i18n-nikki-zh-cn mihomo-meta mihomo-alpha luci-i18n-nikki-ru; do
    printf 'ADBd\0' > "$work/release/$pkg-1.2.3-r1.apk"
done
tar -czf "$work/nikki.tar.gz" -C "$work/release" .
extract_nikki_packages "$work/nikki.tar.gz" "$work/proxy"
[[ $(find "$work/proxy" -name '*.apk' | wc -l) -eq 3 ]] || fail 'only the three selected upstream Nikki packages should be kept'
[[ ! -e $work/proxy/mihomo-meta-1.2.3-r1.apk ]] || fail 'old bundled core must be excluded'
rm "$work/release/luci-app-nikki-1.2.3-r1.apk"
tar -czf "$work/incomplete.tar.gz" -C "$work/release" .
if extract_nikki_packages "$work/incomplete.tar.gz" "$work/proxy" 2>/dev/null; then
    fail 'incomplete Nikki bundle must fail'
fi

for pkg in "${R5C_RESTORE_PACKAGES[@]}" "${PROXY_PACKAGES[@]}"; do
    printf '%s - 1.2.0-r1\n' "$pkg"
done >> "$work/image.manifest"
verify_addon_manifest "$work/image.manifest" yes yes yes
printf '%s\n' 'mihomo - 1.2.0-r1' > "$work/proxy.expected"
verify_addon_versions "$work/image.manifest" "$work/proxy.expected"
printf '%s\n' 'mihomo - 1.1.0-r1' > "$work/proxy.expected"
if verify_addon_versions "$work/image.manifest" "$work/proxy.expected" 2>/dev/null; then
    fail 'a different proxy version must fail even if the package name matches'
fi
printf '%s\n' 'Rockchip add-on tests passed'
