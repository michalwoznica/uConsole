#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "$repo_root/image/artix-openrc/release-baseline.lock"
# shellcheck disable=SC1091
source "$repo_root/image/artix-openrc/rootfs.lock"
# shellcheck disable=SC1091
source "$repo_root/image/artix-openrc/rpi-support.lock"

bundle_dir="${1:-$repo_root/out/baselines/$ARTIX_BASELINE_ID}"

required_commands=(awk bsdtar cmp find grep mktemp sha256sum sort stat wc)
missing=()
for cmd in "${required_commands[@]}"; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
done
if (( ${#missing[@]} != 0 )); then
    printf 'ERROR: missing host commands: %s\n' "${missing[*]}" >&2
    exit 1
fi

if [[ "$ARTIX_BASELINE_STATUS" != accepted ||
      "$ARTIX_BASELINE_REBUILD_MODE" != locked-rebuild ||
      "$ARTIX_BASELINE_LIVE_PACKAGE_REFRESH_ALLOWED" != no ||
      "$ARTIX_BASELINE_LIVE_ROOTFS_DOWNLOAD_ALLOWED" != no ||
      "$ARTIX_BASELINE_CONTAINER_NETWORK" != none ]]; then
    printf 'ERROR: repository Artix baseline lock does not describe a locked offline rebuild.\n' >&2
    exit 1
fi

if [[ ! -d "$bundle_dir" ]]; then
    printf 'ERROR: Artix baseline bundle directory not found: %s\n' "$bundle_dir" >&2
    exit 1
fi
for metadata in baseline.meta SHA256SUMS; do
    if [[ ! -s "$bundle_dir/$metadata" ]]; then
        printf 'ERROR: baseline bundle metadata missing or empty: %s\n' "$bundle_dir/$metadata" >&2
        exit 1
    fi
done

check_hash() {
    local path="$1" expected="$2" actual
    actual="$(sha256sum "$path" | awk '{print $1}')"
    if [[ "$actual" != "$expected" ]]; then
        printf 'ERROR: SHA-256 mismatch for %s\n' "$path" >&2
        printf 'expected: %s\nactual:   %s\n' "$expected" "$actual" >&2
        exit 1
    fi
}

check_hash "$bundle_dir/baseline.meta" "$ARTIX_BASELINE_BUNDLE_META_SHA256"
check_hash "$bundle_dir/SHA256SUMS" "$ARTIX_BASELINE_BUNDLE_FILES_SHA256"

for expected_line in \
    "BASELINE_ID=$ARTIX_BASELINE_ID" \
    "VALIDATED_GIT_COMMIT=$ARTIX_BASELINE_VALIDATED_GIT_COMMIT" \
    "BUILDER_IMAGE=docker.io/library/archlinux@$ARTIX_BASELINE_BUILDER_IMAGE_DIGEST" \
    "VALIDATED_COMPRESSED_IMAGE_SHA256=$ARTIX_BASELINE_IMAGE_COMPRESSED_SHA256" \
    "VALIDATED_RAW_IMAGE_SHA256=$ARTIX_BASELINE_IMAGE_RAW_SHA256" \
    "ROOTFS_RELEASE=$ARTIX_BASELINE_ROOTFS_RELEASE"
do
    grep -Fxq "$expected_line" "$bundle_dir/baseline.meta" || {
        printf 'ERROR: baseline.meta is missing expected identity: %s\n' "$expected_line" >&2
        exit 1
    }
done

checksum_count="$(wc -l < "$bundle_dir/SHA256SUMS" | tr -d ' ')"
if [[ "$checksum_count" != "$ARTIX_BASELINE_TOTAL_PAYLOAD_COUNT" ]]; then
    printf 'ERROR: baseline checksum entry count mismatch: got %s expected %s\n' \
        "$checksum_count" "$ARTIX_BASELINE_TOTAL_PAYLOAD_COUNT" >&2
    exit 1
fi

expected_files="$(mktemp)"
actual_files="$(mktemp)"
cleanup() {
    rm -f "$expected_files" "$actual_files"
}
trap cleanup EXIT HUP INT TERM

awk '
    /^[0-9a-f]{64}  / {
        sub(/^[0-9a-f]{64}  /, "")
        print
        next
    }
    { bad=1 }
    END { exit bad ? 1 : 0 }
' "$bundle_dir/SHA256SUMS" | sort > "$expected_files" || {
    printf 'ERROR: malformed SHA256SUMS in Artix baseline bundle.\n' >&2
    exit 1
}

if grep -Eq '(^/|(^|/)\.\.(/|$))' "$expected_files"; then
    printf 'ERROR: unsafe path found in baseline checksum manifest.\n' >&2
    exit 1
fi

for dir in rootfs kernel support network bluetooth runtime; do
    [[ -d "$bundle_dir/$dir" ]] || {
        printf 'ERROR: required baseline payload directory missing: %s\n' "$bundle_dir/$dir" >&2
        exit 1
    }
done

if find "$bundle_dir/rootfs" "$bundle_dir/kernel" "$bundle_dir/support" \
        "$bundle_dir/network" "$bundle_dir/bluetooth" "$bundle_dir/runtime" \
        -type l -print -quit | grep -q .; then
    printf 'ERROR: symlinks are not permitted in Artix baseline payload directories.\n' >&2
    exit 1
fi

(
    cd "$bundle_dir"
    find rootfs kernel support network bluetooth runtime -type f -print | sort
) > "$actual_files"

if ! cmp -s "$expected_files" "$actual_files"; then
    printf 'ERROR: baseline payload file set differs from SHA256SUMS.\n' >&2
    diff -u "$expected_files" "$actual_files" >&2 || true
    exit 1
fi

printf 'Checking all Artix baseline payload hashes...\n'
(
    cd "$bundle_dir"
    sha256sum -c SHA256SUMS >/dev/null
)

count_payloads() {
    find "$bundle_dir/$1" -maxdepth 1 -type f -name '*.pkg.tar.*' ! -name '*.sig' | wc -l | tr -d ' '
}

network_count="$(count_payloads network)"
bluetooth_count="$(count_payloads bluetooth)"
runtime_count="$(count_payloads runtime)"
if [[ "$network_count" != "$ARTIX_BASELINE_NETWORK_PAYLOAD_COUNT" ||
      "$bluetooth_count" != "$ARTIX_BASELINE_BLUETOOTH_PAYLOAD_COUNT" ||
      "$runtime_count" != "$ARTIX_BASELINE_RUNTIME_PAYLOAD_COUNT" ]]; then
    printf 'ERROR: one or more Artix package-closure counts differ from the accepted baseline.\n' >&2
    printf 'network=%s/%s bluetooth=%s/%s runtime=%s/%s\n' \
        "$network_count" "$ARTIX_BASELINE_NETWORK_PAYLOAD_COUNT" \
        "$bluetooth_count" "$ARTIX_BASELINE_BLUETOOTH_PAYLOAD_COUNT" \
        "$runtime_count" "$ARTIX_BASELINE_RUNTIME_PAYLOAD_COUNT" >&2
    exit 1
fi

rootfs="$bundle_dir/rootfs/$ARTIX_BASELINE_ROOTFS_FILENAME"
kernel="$bundle_dir/kernel/$ARTIX_BASELINE_KERNEL_FILENAME"
firmware="$bundle_dir/support/$ARTIX_BASELINE_FIRMWARE_FILENAME"
bootloader="$bundle_dir/support/$ARTIX_BASELINE_BOOTLOADER_FILENAME"

for path in "$rootfs" "$kernel" "$firmware" "$bootloader"; do
    [[ -s "$path" ]] || {
        printf 'ERROR: required accepted baseline input missing: %s\n' "$path" >&2
        exit 1
    }
done

if [[ "$(stat -Lc '%s' "$rootfs")" != "$ARTIX_BASELINE_ROOTFS_SIZE" ]]; then
    printf 'ERROR: accepted ARMtix rootfs size mismatch.\n' >&2
    exit 1
fi
check_hash "$rootfs" "$ARTIX_BASELINE_ROOTFS_SHA256"
check_hash "$kernel" "$ARTIX_BASELINE_KERNEL_SHA256"
check_hash "$firmware" "$ARTIX_BASELINE_FIRMWARE_SHA256"
check_hash "$bootloader" "$ARTIX_BASELINE_BOOTLOADER_SHA256"

if [[ "$ROOTFS_RELEASE" != "$ARTIX_BASELINE_ROOTFS_RELEASE" ||
      "$ROOTFS_FILENAME" != "$ARTIX_BASELINE_ROOTFS_FILENAME" ||
      "$ROOTFS_SHA256" != "$ARTIX_BASELINE_ROOTFS_SHA256" ]]; then
    printf 'ERROR: current Artix rootfs lock differs from the accepted release baseline.\n' >&2
    exit 1
fi

pkginfo_value() {
    local package_file="$1" key="$2"
    bsdtar -xOf "$package_file" .PKGINFO 2>/dev/null |
        awk -F ' = ' -v key="$key" '$1 == key { print $2; exit }'
}

verify_package_identity() {
    local package_file="$1" expected_name="$2" expected_version="$3" expected_arch="$4"
    local actual_name actual_version actual_arch
    actual_name="$(pkginfo_value "$package_file" pkgname)"
    actual_version="$(pkginfo_value "$package_file" pkgver)"
    actual_arch="$(pkginfo_value "$package_file" arch)"
    if [[ "$actual_name" != "$expected_name" ||
          "$actual_version" != "$expected_version" ||
          "$actual_arch" != "$expected_arch" ]]; then
        printf 'ERROR: package identity mismatch: %s\n' "$package_file" >&2
        printf 'expected: %s %s %s\nactual:   %s %s %s\n' \
            "$expected_name" "$expected_version" "$expected_arch" \
            "$actual_name" "$actual_version" "$actual_arch" >&2
        exit 1
    fi
}

verify_package_identity "$kernel" linux-uconsole "${ARTIX_BASELINE_KERNEL_RELEASE%-uconsole}" aarch64
verify_package_identity "$firmware" "$RPI_FIRMWARE_PKGNAME" "$RPI_FIRMWARE_PKGVER" any
verify_package_identity "$bootloader" "$RPI_BOOTLOADER_PKGNAME" "$RPI_BOOTLOADER_PKGVER" any

while IFS= read -r -d '' package_file; do
    arch="$(pkginfo_value "$package_file" arch)"
    if [[ "$arch" != aarch64 && "$arch" != any ]]; then
        printf 'ERROR: unsupported target package architecture in baseline bundle: %s (%s)\n' \
            "$package_file" "$arch" >&2
        exit 1
    fi
done < <(
    find "$bundle_dir/network" "$bundle_dir/bluetooth" "$bundle_dir/runtime" \
        -maxdepth 1 -type f -name '*.pkg.tar.*' ! -name '*.sig' -print0
)

printf 'PASS: Artix baseline bundle metadata, file set, hashes and package identities verified.\n'
