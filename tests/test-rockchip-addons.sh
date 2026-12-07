#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
workflow=.github/workflows/build-rockchip-25.12.x.yml
awk '/name: Upload ImmortWrt as release assets/{getline; guarded=($0 ~ /github\.ref == .refs\/heads\/master./)} END{exit !guarded}' "$workflow" \
    || fail 'the Release step must be restricted to master'
grep -q 'actions/upload-artifact@' "$workflow" || fail 'CI must provide a test artifact'

source rockchip/addons25.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Mock only external HTTP responses; exercise validation of real release selection.
gh() {
    [[ $1 == api ]] || return 1
    case $2 in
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
printf '%s\n' 'Rockchip add-on tests passed'
