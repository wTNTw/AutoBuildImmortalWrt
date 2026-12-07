#!/usr/bin/env bash
# Helpers shared by the SDK, ImageBuilder, and artifact verification.
MAOFAN_PACKAGES=(maofan-data luci-app-maofan luci-theme-maofan maofan-stun)
ISTORE_ENHANCE_PACKAGES=(app-meta-istoreenhance istoreenhance luci-app-istoreenhance luci-i18n-istoreenhance-zh-cn)
NIKKI_PACKAGES=(nikki luci-app-nikki luci-i18n-nikki-zh-cn)
PROXY_PACKAGES=("${NIKKI_PACKAGES[@]}" mihomo)
R5C_RESTORE_PACKAGES=(
    iptables-mod-nfqueue kmod-ipt-nfqueue kmod-nfnetlink-queue kmod-nft-queue
    bpftool-minimal dosfstools exfat-fsck exfat-mkfs kmod-fs-msdos
    kmod-nls-cp932 kmod-nls-cp936 kmod-nls-cp950
)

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

# The template is a fixed, caller-supplied asset name; @TAG@ is replaced with the release tag.
resolve_proxy_asset() {
    local repo=$1 template=$2 asset name tag digest url extra
    local pattern='^[A-Za-z0-9_.@-]+$'
    [[ $template =~ $pattern ]] || return 1
    asset=$(gh api "repos/$repo/releases/latest" --jq '
        select(.draft == false and .prerelease == false)
        | .tag_name as $tag
        | ("'"$template"'" | sub("@TAG@"; $tag)) as $name
        | [.assets[] | select(.name == $name)] | select(length == 1) | .[0]
        | [$tag, .name, .digest, .browser_download_url] | @tsv') || return 1
    IFS=$'\t' read -r tag name digest url extra <<< "$asset"
    if [[ $asset == *$'\n'* || ! $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ||
          $name != "${template/@TAG@/$tag}" || ! $digest =~ ^sha256:[a-f0-9]{64}$ ||
          $url != "https://github.com/$repo/releases/download/$tag/$name" || -n $extra ]]; then
        echo "Missing or invalid stable asset or SHA256 for $repo ($template)" >&2
        return 1
    fi
    printf '%s %s %s %s\n' "$tag" "$name" "$digest" "$url"
}

extract_nikki_packages() {
    local archive=$1 dest=$2 pkg entry base listing
    local -a members=() selected=()
    listing=$(tar -tzf "$archive") || return 1
    for pkg in "${NIKKI_PACKAGES[@]}"; do
        members=()
        while IFS= read -r entry; do
            base=${entry#./}
            if [[ $base == "$pkg-"[0-9]*.apk && $base != */* ]]; then
                members+=("$entry")
            fi
        done <<< "$listing"
        if ((${#members[@]} != 1)); then
            printf 'Expected exactly one %s APK in the official Nikki release\n' "$pkg" >&2
            return 1
        fi
        selected+=("${members[0]}")
    done
    for entry in "${selected[@]}"; do
        base=${entry#./}
        tar -xOzf "$archive" -- "$entry" > "$dest/$base" || return 1
        if [[ $(head -c3 "$dest/$base") != ADB ]]; then
            echo "Not a native APK v3 package: $base" >&2
            return 1
        fi
    done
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
    local manifest=$1 maofan=$2 enhance=$3 proxy=${4:-no} pkg
    local -a packages=()
    [[ $maofan != yes ]] || packages+=("${MAOFAN_PACKAGES[@]}")
    [[ $enhance != yes ]] || packages+=("${ISTORE_ENHANCE_PACKAGES[@]}")
    if [[ $proxy == yes ]]; then
        packages+=("${PROXY_PACKAGES[@]}")
        [[ $maofan != yes ]] || packages+=("${R5C_RESTORE_PACKAGES[@]}")
    fi
    for pkg in "${packages[@]}"; do
        if ! awk -v name="$pkg" '$1 == name {found=1} END {exit !found}' "$manifest"; then
            printf 'Required add-on missing from image manifest: %s\n' "$pkg" >&2
            return 1
        fi
    done
}

verify_addon_versions() {
    local manifest=$1 expected=$2 line
    [[ -s $expected ]] || { echo 'Missing expected Nikki/Mihomo package versions' >&2; return 1; }
    while IFS= read -r line; do
        if ! grep -Fxq -- "$line" "$manifest"; then
            printf 'Requested package version missing from image manifest: %s\n' "$line" >&2
            return 1
        fi
    done < "$expected"
}
