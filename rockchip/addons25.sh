#!/usr/bin/env bash
# Helpers shared by the SDK, ImageBuilder, and artifact verification.
MAOFAN_PACKAGES=(maofan-data luci-app-maofan luci-theme-maofan maofan-stun)
ISTORE_ENHANCE_PACKAGES=(app-meta-istoreenhance istoreenhance luci-app-istoreenhance luci-i18n-istoreenhance-zh-cn)

resolve_maofan_source() {
    local requested=$1 tag commit
    local repo=repos/huladabang/luci-theme-maofan
    local release=$repo/releases/latest
    local tag_pattern='^v?[0-9]+\.[0-9]+\.[0-9]+$'
    if [[ -n $requested ]]; then
        [[ $requested =~ $tag_pattern ]] || { echo 'MaoFan tag must name a stable version (for example v1.2.0)' >&2; return 1; }
        release=$repo/releases/tags/$requested
    fi
    tag=$(gh api "$release" --jq 'select(.draft == false and .prerelease == false) | .tag_name') || return 1
    [[ $tag =~ $tag_pattern && ( -z $requested || $tag == "$requested" ) ]] || {
        echo 'No matching stable MaoFan release was found' >&2; return 1;
    }
    commit=$(gh api "$repo/commits/$tag" --jq .sha) || return 1
    [[ $commit =~ ^[0-9a-f]{40}$ ]] || { echo 'Invalid MaoFan source commit' >&2; return 1; }
    printf '%s %s\n' "$tag" "$commit"
}

collect_maofan_packages() {
    local src=$1 dest=$2 pkg archive version expected_version=''
    local -a matches archives=()
    for pkg in "${MAOFAN_PACKAGES[@]}"; do
        mapfile -d '' -t matches < <(find "$src" -type f -name "$pkg-[0-9]*.apk" -print0)
        if ((${#matches[@]} != 1)); then
            printf 'Expected exactly one native APK for %s, found %s\n' "$pkg" "${#matches[@]}" >&2
            return 1
        fi
        archive=${matches[0]##*/}
        version=${archive#"$pkg-"}
        if [[ -n $expected_version && $version != "$expected_version" ]]; then
            echo "Mismatched MaoFan package version: $archive" >&2
            return 1
        fi
        expected_version=$version
        if [[ $(head -c3 "${matches[0]}") != ADB ]]; then
            echo "Not a native APK v3 package: $archive" >&2
            return 1
        fi
        archives+=("${matches[0]}")
    done
    cp -- "${archives[@]}" "$dest/"
}

append_addon_repository() {
    local file=$1 repo=$2
    grep -Fxq "$repo" "$file" || printf '\n%s\n' "$repo" >> "$file"
}

verify_addon_manifest() {
    local manifest=$1 maofan=$2 enhance=$3 pkg
    local -a packages=()
    [[ $maofan != yes ]] || packages+=("${MAOFAN_PACKAGES[@]}")
    [[ $enhance != yes ]] || packages+=("${ISTORE_ENHANCE_PACKAGES[@]}")
    for pkg in "${packages[@]}"; do
        if ! awk -v name="$pkg" '$1 == name {found=1} END {exit !found}' "$manifest"; then
            printf 'Required add-on missing from image manifest: %s\n' "$pkg" >&2
            return 1
        fi
    done
}
