#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "$repo_root/image/artix-openrc/release-baseline.lock"

container_runtime="${CONTAINER_RUNTIME:-podman}"
bundle_dir="${UCONSOLE_ARTIX_BASELINE_BUNDLE_DIR:-$repo_root/out/baselines/$ARTIX_BASELINE_ID}"
workdir="${UCONSOLE_ARTIX_LOCKED_BUILD_DIR:-$repo_root/build/locked-rebuild/$ARTIX_BASELINE_ID}"
artifact_dir="${UCONSOLE_ARTIX_LOCKED_ARTIFACT_DIR:-$repo_root/out/locked-rebuild/$ARTIX_BASELINE_ID}"
immutable_builder_ref="docker.io/library/archlinux@$ARTIX_BASELINE_BUILDER_IMAGE_DIGEST"
builder_ref="${UCONSOLE_ARTIX_LOCKED_BUILDER_IMAGE:-$immutable_builder_ref}"

case "$container_runtime" in
    podman)
        container_cmd=(sudo -n podman)
        image_exists_cmd=(sudo -n podman image exists "$builder_ref")
        image_id_cmd=(sudo -n podman image inspect --format '{{.Id}}' "$builder_ref")
        image_digest_cmd=(sudo -n podman image inspect --format '{{.Digest}}' "$builder_ref")
        ;;
    docker)
        container_cmd=(docker)
        image_exists_cmd=(docker image inspect "$builder_ref")
        image_id_cmd=(docker image inspect --format '{{.Id}}' "$builder_ref")
        image_digest_cmd=(docker image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' "$builder_ref")
        ;;
    *)
        printf 'ERROR: CONTAINER_RUNTIME must be podman or docker, got: %s\n' \
            "$container_runtime" >&2
        exit 1
        ;;
esac

required_commands=(
    awk blkid blockdev bsdtar cmp diff e2fsck find fsck.vfat grep losetup
    mkfs.ext4 mkfs.vfat mount mountpoint readlink rsync sfdisk sha256sum
    sort sudo sync truncate umount wc zstd
)
missing=()
for cmd in "${required_commands[@]}"; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
done
command -v "$container_runtime" >/dev/null 2>&1 || missing+=("$container_runtime")
if (( ${#missing[@]} != 0 )); then
    printf 'ERROR: missing host commands: %s\n' "${missing[*]}" >&2
    exit 1
fi

if [[ "$ARTIX_BASELINE_STATUS" != accepted ||
      "$ARTIX_BASELINE_REBUILD_MODE" != locked-rebuild ||
      "$ARTIX_BASELINE_LIVE_PACKAGE_REFRESH_ALLOWED" != no ||
      "$ARTIX_BASELINE_LIVE_ROOTFS_DOWNLOAD_ALLOWED" != no ||
      "$ARTIX_BASELINE_CONTAINER_NETWORK" != none ]]; then
    printf 'ERROR: repository Artix baseline lock does not permit locked offline rebuilding.\n' >&2
    exit 1
fi

printf 'Authenticating sudo for locked Artix baseline rebuild...\n'
sudo -v

sudo_keepalive_pid=""
cleanup_sudo_keepalive() {
    if [[ -n "$sudo_keepalive_pid" ]]; then
        kill "$sudo_keepalive_pid" 2>/dev/null || true
        wait "$sudo_keepalive_pid" 2>/dev/null || true
    fi
}
trap cleanup_sudo_keepalive EXIT HUP INT TERM
(
    while sleep 60; do
        sudo -n -v || exit 1
    done
) &
sudo_keepalive_pid=$!

printf 'Verifying accepted Artix baseline bundle against repository lock...\n'
bash "$repo_root/scripts/verify-artix-openrc-baseline-bundle.sh" "$bundle_dir"

if ! "${image_exists_cmd[@]}" >/dev/null 2>&1; then
    printf 'ERROR: locked rebuild requires the validated builder image to exist locally: %s\n' \
        "$builder_ref" >&2
    printf 'Refusing to pull or substitute a builder image in locked-rebuild mode.\n' >&2
    exit 1
fi

builder_image_id="$("${image_id_cmd[@]}")"
builder_image_id="${builder_image_id#sha256:}"
if [[ "$builder_image_id" != "$ARTIX_BASELINE_BUILDER_IMAGE_ID" ]]; then
    printf 'ERROR: local builder image ID differs from the accepted Artix baseline.\n' >&2
    printf 'expected: %s\nactual:   %s\n' \
        "$ARTIX_BASELINE_BUILDER_IMAGE_ID" "$builder_image_id" >&2
    exit 1
fi

if [[ "$container_runtime" == podman ]]; then
    builder_digest="$("${image_digest_cmd[@]}")"
    if [[ "$builder_digest" != "$ARTIX_BASELINE_BUILDER_IMAGE_DIGEST" ]]; then
        printf 'ERROR: local builder image digest differs from the accepted Artix baseline.\n' >&2
        printf 'expected: %s\nactual:   %s\n' \
            "$ARTIX_BASELINE_BUILDER_IMAGE_DIGEST" "$builder_digest" >&2
        exit 1
    fi
    builder_run_ref="$builder_image_id"
else
    repo_digests="$("${image_digest_cmd[@]}")"
    if ! grep -Fq "@$ARTIX_BASELINE_BUILDER_IMAGE_DIGEST" <<<"$repo_digests"; then
        printf 'ERROR: local Docker image does not carry the accepted Artix builder digest.\n' >&2
        exit 1
    fi
    builder_run_ref="sha256:$builder_image_id"
fi

rootfs="$bundle_dir/rootfs/$ARTIX_BASELINE_ROOTFS_FILENAME"
kernel="$bundle_dir/kernel/$ARTIX_BASELINE_KERNEL_FILENAME"
firmware="$bundle_dir/support/$ARTIX_BASELINE_FIRMWARE_FILENAME"
bootloader="$bundle_dir/support/$ARTIX_BASELINE_BOOTLOADER_FILENAME"
network_dir="$bundle_dir/network"
bluetooth_dir="$bundle_dir/bluetooth"
runtime_dir="$bundle_dir/runtime"

printf 'Locked rebuild mode: %s\n' "$ARTIX_BASELINE_REBUILD_MODE"
printf 'Accepted Artix baseline: %s\n' "$ARTIX_BASELINE_ID"
printf 'Baseline bundle: %s\n' "$bundle_dir"
printf 'Builder image ID: %s\n' "$builder_image_id"
printf 'Workspace: %s\n' "$workdir"
printf 'Artifacts: %s\n' "$artifact_dir"
printf 'Container networking: disabled\n'
printf 'Live package refresh: forbidden\n'
printf 'Live rootfs download: forbidden\n'

sudo -n rm -rf "$workdir" "$artifact_dir"
mkdir -p "$workdir" "$artifact_dir"
chmod 0755 "$workdir" "$artifact_dir"

printf 'Composing complete Artix/OpenRC rootfs from locked inputs...\n'
"${container_cmd[@]}" run --rm --network none \
    -e ARMTIX_ROOTFS_ARCHIVE=/baseline/rootfs/"$ARTIX_BASELINE_ROOTFS_FILENAME" \
    -v "$repo_root:/repo:ro" \
    -v "$bundle_dir:/baseline:ro" \
    -v "$workdir:/work" \
    "$builder_run_ref" \
    bash -lc '
        set -euo pipefail
        export LC_ALL=C

        required=(awk bash bsdtar depmod find grep modinfo pacman readlink sha256sum sort stat)
        missing=()
        for cmd in "${required[@]}"; do
            command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
        done
        if (( ${#missing[@]} != 0 )); then
            printf "ERROR: pinned builder lacks required offline tools: %s\\n" "${missing[*]}" >&2
            exit 1
        fi

        bash /repo/scripts/build-artix-openrc-rootfs.sh \
            /work/rootfs \
            /baseline/kernel/'"$ARTIX_BASELINE_KERNEL_FILENAME"' \
            /baseline/support/'"$ARTIX_BASELINE_FIRMWARE_FILENAME"' \
            /baseline/support/'"$ARTIX_BASELINE_BOOTLOADER_FILENAME"'

        bash /repo/scripts/configure-artix-openrc-networking.sh \
            /work/rootfs \
            /baseline/network

        bash /repo/scripts/configure-artix-openrc-bluetooth.sh \
            /work/rootfs \
            /baseline/bluetooth

        bash /repo/scripts/configure-artix-openrc-elogind.sh \
            /work/rootfs

        bash /repo/scripts/configure-artix-openrc-runtime.sh \
            /work/rootfs \
            /baseline/runtime

        bash /repo/scripts/finalize-artix-openrc-rootfs.sh \
            /work/rootfs
    '

printf 'Recording locked-rebuild package inventory...\n'
final_inventory="$workdir/final-packages.txt"
sudo -n bash -s -- "$workdir/rootfs" "$final_inventory" <<'INVENTORY_SCRIPT'
set -euo pipefail
export LC_ALL=C
rootfs="$1"
output="$2"
: > "$output"
while IFS= read -r -d '' desc; do
    awk '
        $0 == "%NAME%" { getline; name=$0 }
        $0 == "%VERSION%" { getline; version=$0 }
        END { if (name != "" && version != "") printf "%s\t%s\n", name, version }
    ' "$desc" >> "$output"
done < <(
    find "$rootfs/var/lib/pacman/local" \
        -mindepth 2 -maxdepth 2 -type f -name desc -print0
)
sort -u -o "$output" "$output"
INVENTORY_SCRIPT
sudo -n chown "$(id -u):$(id -g)" "$final_inventory"

final_inventory_count="$(wc -l < "$final_inventory" | tr -d ' ')"
final_inventory_sha="$(sha256sum "$final_inventory" | awk '{print $1}')"
if [[ "$final_inventory_count" != "$ARTIX_BASELINE_FINAL_PACKAGE_COUNT" ||
      "$final_inventory_sha" != "$ARTIX_BASELINE_FINAL_INVENTORY_SHA256" ]]; then
    printf 'ERROR: completed locked rebuild package inventory differs from accepted Artix baseline.\n' >&2
    printf 'package_count: got %s expected %s\n' \
        "$final_inventory_count" "$ARTIX_BASELINE_FINAL_PACKAGE_COUNT" >&2
    printf 'inventory_sha256: got %s expected %s\n' \
        "$final_inventory_sha" "$ARTIX_BASELINE_FINAL_INVENTORY_SHA256" >&2
    exit 1
fi

printf 'Building and validating partitioned Artix/OpenRC microSD image...\n'
sudo -n bash "$repo_root/scripts/build-artix-openrc-image.sh" \
    "$workdir/rootfs" \
    "$kernel" \
    "$artifact_dir"
sudo -n chown -R "$(id -u):$(id -g)" "$artifact_dir"

manifest="$artifact_dir/uconsole-artix-openrc-${ARTIX_BASELINE_ROOTFS_RELEASE}-cm4.manifest"
raw_sha_file="$artifact_dir/uconsole-artix-openrc-${ARTIX_BASELINE_ROOTFS_RELEASE}-cm4.img.sha256"
compressed="$artifact_dir/uconsole-artix-openrc-${ARTIX_BASELINE_ROOTFS_RELEASE}-cm4.img.zst"
for path in "$manifest" "$raw_sha_file" "$compressed"; do
    [[ -s "$path" ]] || {
        printf 'ERROR: locked rebuild artifact missing: %s\n' "$path" >&2
        exit 1
    }
done

for expected_line in \
    'checkpoint=artix-openrc' \
    'target=artix-openrc' \
    'init_system=openrc' \
    "rootfs_release=$ARTIX_BASELINE_ROOTFS_RELEASE" \
    "rootfs_filename=$ARTIX_BASELINE_ROOTFS_FILENAME" \
    "rootfs_sha256=$ARTIX_BASELINE_ROOTFS_SHA256" \
    "kernel_release=$ARTIX_BASELINE_KERNEL_RELEASE" \
    "linux_uconsole_package_filename=$ARTIX_BASELINE_KERNEL_FILENAME" \
    "linux_uconsole_package_sha256=$ARTIX_BASELINE_KERNEL_SHA256" \
    'network_service=NetworkManager' \
    'bluetooth_service=bluetoothd' \
    'brightness_service=uconsole-brightness-keys' \
    'clock_boot_service=swclock' \
    'time_sync_service=chrony' \
    'elogind_service=elogind' \
    'initramfs_loaded=no' \
    'uboot_used=no'
do
    grep -Fxq "$expected_line" "$manifest" || {
        printf 'ERROR: locked rebuild manifest missing expected identity: %s\n' "$expected_line" >&2
        exit 1
    }
done

raw_sha="$(awk 'NF {print $1; exit}' "$raw_sha_file")"
compressed_sha="$(sha256sum "$compressed" | awk '{print $1}')"
if [[ "$ARTIX_BASELINE_BYTE_IDENTICAL_IMAGE_REQUIRED" == yes ]]; then
    if [[ "$raw_sha" != "$ARTIX_BASELINE_IMAGE_RAW_SHA256" ||
          "$compressed_sha" != "$ARTIX_BASELINE_IMAGE_COMPRESSED_SHA256" ]]; then
        printf 'ERROR: locked rebuild is not byte-identical to accepted Artix image.\n' >&2
        exit 1
    fi
fi

printf '\n=== ARTIX LOCKED REBUILD ===\n'
printf 'baseline_id=%s\n' "$ARTIX_BASELINE_ID"
printf 'validated_git_commit=%s\n' "$ARTIX_BASELINE_VALIDATED_GIT_COMMIT"
printf 'builder_image_id=%s\n' "$builder_image_id"
printf 'builder_image_digest=%s\n' "$ARTIX_BASELINE_BUILDER_IMAGE_DIGEST"
printf 'container_network=none\n'
printf 'live_package_refresh=no\n'
printf 'live_rootfs_download=no\n'
printf 'final_package_count=%s\n' "$final_inventory_count"
printf 'final_inventory_sha256=%s\n' "$final_inventory_sha"
printf 'accepted_final_inventory_sha256=%s\n' "$ARTIX_BASELINE_FINAL_INVENTORY_SHA256"
printf 'raw_image_sha256=%s\n' "$raw_sha"
printf 'accepted_raw_image_sha256=%s\n' "$ARTIX_BASELINE_IMAGE_RAW_SHA256"
printf 'compressed_image_sha256=%s\n' "$compressed_sha"
printf 'accepted_compressed_image_sha256=%s\n' "$ARTIX_BASELINE_IMAGE_COMPRESSED_SHA256"
printf 'byte_identical_image_required=%s\n' "$ARTIX_BASELINE_BYTE_IDENTICAL_IMAGE_REQUIRED"
printf '=== END ARTIX LOCKED REBUILD ===\n'
printf '\nPASS: Artix baseline rebuilt from exact captured inputs with exact accepted package inventory and container networking disabled.\n'
