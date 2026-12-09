#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "$repo_root/image/artix-openrc/release-baseline.lock"

container_runtime="${CONTAINER_RUNTIME:-podman}"
bundle_dir="${UCONSOLE_ARTIX_BASELINE_BUNDLE_DIR:-$repo_root/out/baselines/$ARTIX_BASELINE_ID}"
archive_url_override="${UCONSOLE_ARTIX_BASELINE_ARCHIVE_URL:-}"
immutable_builder_ref="docker.io/library/archlinux@$ARTIX_BASELINE_BUILDER_IMAGE_DIGEST"

required_commands=(awk curl git mkdir mktemp mv rm sha256sum stat tar zstd)
missing=()
for cmd in "${required_commands[@]}"; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
done
command -v "$container_runtime" >/dev/null 2>&1 || missing+=("$container_runtime")
if (( ${#missing[@]} != 0 )); then
    printf 'ERROR: missing host commands: %s\n' "${missing[*]}" >&2
    exit 1
fi

case "$container_runtime" in
    podman)
        printf 'Authenticating sudo for pinned builder-image preparation...\n'
        sudo -v
        image_cmd=(sudo -n podman)
        ;;
    docker)
        image_cmd=(docker)
        ;;
    *)
        printf 'ERROR: CONTAINER_RUNTIME must be podman or docker, got: %s\n' \
            "$container_runtime" >&2
        exit 1
        ;;
esac

check_archive() {
    local archive="$1" actual_size actual_sha
    actual_size="$(stat -Lc '%s' "$archive")"
    if [[ "$actual_size" != "$ARTIX_BASELINE_ARCHIVE_SIZE" ]]; then
        printf 'ERROR: Artix baseline archive size mismatch.\n' >&2
        printf 'expected: %s\nactual:   %s\n' \
            "$ARTIX_BASELINE_ARCHIVE_SIZE" "$actual_size" >&2
        return 1
    fi
    actual_sha="$(sha256sum "$archive" | awk '{print $1}')"
    if [[ "$actual_sha" != "$ARTIX_BASELINE_ARCHIVE_SHA256" ]]; then
        printf 'ERROR: Artix baseline archive SHA-256 mismatch.\n' >&2
        printf 'expected: %s\nactual:   %s\n' \
            "$ARTIX_BASELINE_ARCHIVE_SHA256" "$actual_sha" >&2
        return 1
    fi
}

release_slug_from_origin() {
    local origin="$1" slug=""
    case "$origin" in
        https://github.com/*)
            slug="${origin#https://github.com/}"
            ;;
        git@github.com:*)
            slug="${origin#git@github.com:}"
            ;;
        ssh://git@github.com/*)
            slug="${origin#ssh://git@github.com/}"
            ;;
        *)
            return 1
            ;;
    esac
    slug="${slug%.git}"
    [[ "$slug" == */* && "$slug" != */*/* ]] || return 1
    printf '%s\n' "$slug"
}

tmp_root="$(mktemp -d)"
cleanup() {
    rm -rf -- "$tmp_root"
}
trap cleanup EXIT HUP INT TERM

if [[ -d "$bundle_dir" ]]; then
    printf 'Existing Artix baseline bundle found; verifying instead of downloading:\n  %s\n' \
        "$bundle_dir"
    bash "$repo_root/scripts/verify-artix-openrc-baseline-bundle.sh" "$bundle_dir"
else
    archive="$tmp_root/$ARTIX_BASELINE_ARCHIVE_FILENAME"
    if [[ -n "$archive_url_override" ]]; then
        archive_url="$archive_url_override"
    else
        origin="$(git -C "$repo_root" remote get-url origin 2>/dev/null || true)"
        if ! repo_slug="$(release_slug_from_origin "$origin")"; then
            printf 'ERROR: cannot derive a GitHub owner/repository from origin:\n  %s\n' \
                "${origin:-<unset>}" >&2
            printf 'Set UCONSOLE_ARTIX_BASELINE_ARCHIVE_URL to the exact release-asset URL to override.\n' >&2
            exit 1
        fi
        archive_url="https://github.com/$repo_slug/releases/download/$ARTIX_BASELINE_RELEASE_TAG/$ARTIX_BASELINE_ARCHIVE_FILENAME"
    fi

    printf 'Downloading pinned Artix baseline archive:\n  %s\n' "$archive_url"
    curl -fL --retry 3 --connect-timeout 15 --progress-bar \
        -o "$archive" "$archive_url"
    check_archive "$archive"

    extract_root="$tmp_root/extract"
    mkdir -p "$extract_root"
    zstd -dc -- "$archive" | tar -xf - -C "$extract_root"
    extracted="$extract_root/$ARTIX_BASELINE_ID"
    if [[ ! -d "$extracted" ]]; then
        printf 'ERROR: release archive did not contain expected top-level baseline directory: %s\n' \
            "$ARTIX_BASELINE_ID" >&2
        exit 1
    fi

    bash "$repo_root/scripts/verify-artix-openrc-baseline-bundle.sh" "$extracted"
    mkdir -p "$(dirname "$bundle_dir")"
    if [[ -e "$bundle_dir" ]]; then
        printf 'ERROR: baseline destination appeared during preparation; refusing to overwrite:\n  %s\n' \
            "$bundle_dir" >&2
        exit 1
    fi
    mv -- "$extracted" "$bundle_dir"
    printf 'Installed verified Artix baseline bundle:\n  %s\n' "$bundle_dir"
fi

builder_lookup_ref=""
for candidate in "$immutable_builder_ref" "$ARTIX_BASELINE_BUILDER_IMAGE_REFERENCE"; do
    if "${image_cmd[@]}" image exists "$candidate" >/dev/null 2>&1; then
        builder_lookup_ref="$candidate"
        break
    fi
done

if [[ -z "$builder_lookup_ref" ]]; then
    printf 'Pulling exact pinned builder image by digest:\n  %s\n' "$immutable_builder_ref"
    "${image_cmd[@]}" pull "$immutable_builder_ref"
    builder_lookup_ref="$immutable_builder_ref"
fi

builder_id="$("${image_cmd[@]}" image inspect --format '{{.Id}}' "$builder_lookup_ref")"
builder_id="${builder_id#sha256:}"
if [[ "$builder_id" != "$ARTIX_BASELINE_BUILDER_IMAGE_ID" ]]; then
    printf 'ERROR: pinned builder image ID mismatch.\n' >&2
    printf 'expected: %s\nactual:   %s\n' \
        "$ARTIX_BASELINE_BUILDER_IMAGE_ID" "$builder_id" >&2
    exit 1
fi

if [[ "$container_runtime" == podman ]]; then
    builder_digest="$("${image_cmd[@]}" image inspect --format '{{.Digest}}' "$builder_lookup_ref")"
    if [[ "$builder_digest" != "$ARTIX_BASELINE_BUILDER_IMAGE_DIGEST" ]]; then
        printf 'ERROR: pinned builder image digest mismatch.\n' >&2
        printf 'expected: %s\nactual:   %s\n' \
            "$ARTIX_BASELINE_BUILDER_IMAGE_DIGEST" "$builder_digest" >&2
        exit 1
    fi
else
    repo_digests="$("${image_cmd[@]}" image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' "$builder_lookup_ref")"
    if ! grep -Fq "@$ARTIX_BASELINE_BUILDER_IMAGE_DIGEST" <<<"$repo_digests"; then
        printf 'ERROR: pinned Docker builder image digest mismatch.\n' >&2
        exit 1
    fi
fi

printf '\n=== ARTIX RELEASE BASELINE PREPARED ===\n'
printf 'baseline_id=%s\n' "$ARTIX_BASELINE_ID"
printf 'bundle_dir=%s\n' "$bundle_dir"
printf 'archive_sha256=%s\n' "$ARTIX_BASELINE_ARCHIVE_SHA256"
printf 'builder_image_id=%s\n' "$builder_id"
printf 'builder_image_digest=%s\n' "$ARTIX_BASELINE_BUILDER_IMAGE_DIGEST"
printf 'RESULT: PASS - exact release baseline and pinned builder are ready for offline locked rebuild\n'
