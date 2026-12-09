# Project scripts

Automation added here should support reproducible source verification, building, validation, packaging, or image creation.

Shared scripts should avoid distro- or init-system-specific assumptions where practical.

Scripts should fail clearly and must not hide important build inputs such as source commit hashes.

## Executable-bit policy

Shell scripts should be committed executable (`100755`) for normal local use.

Checkpoint ZIP handling can lose Unix mode bits in some extraction/repackaging
paths. CI workflows therefore invoke project shell validators explicitly with
`bash ./scripts/<name>.sh` rather than relying on the executable bit. This
prevents archive metadata loss from turning a valid source checkpoint into a
spurious CI `Permission denied` failure.

Stage 7 adds:

- `stage-kernel-package.sh` — create a self-contained `linux-uconsole` makepkg
  workspace without duplicating authoritative project sources in Git;
- `validate-kernel-config-package.sh` — compose the full pinned source tree,
  execute the actual PKGBUILD `prepare()` path, resolve the uConsole kernel
  config, and stop before the Stage 8 full build.

Stage 8 adds:

- `validate-full-kernel-build.sh` — execute the real staged PKGBUILD
  `prepare()`, `build()` and `package()` paths, validate the built kernel
  image/modules/DTBs, apply the uConsole DTBO to the CM4 DTB, and inspect the
  temporary package root.

## CI timeout policy

Long-running kernel/image workflows should use the hosting platform's current
maximum job timeout unless a lower limit is specifically justified.

For GitHub Actions, verify the platform limit before changing workflow
timeouts. At Stage 8 completion, the maximum/default job timeout is 360
minutes, so full kernel/image jobs use `timeout-minutes: 360`.

Stage 9A adds:

- `validate-arch-rootfs-pin.sh` — download the versioned Arch Linux ARM
  Raspberry Pi AArch64 rootfs, validate size/MD5/OpenPGP signature, extract it,
  and report the stock kernel/boot package inventory needed by Stage 9B.

Stage 9B adds:

- `validate-arch-rootfs-integration.sh` — authenticate and extract the pinned
  ARM rootfs, cross-build the real aarch64 `linux-uconsole` package, perform
  the pacman-managed stock-kernel/U-Boot replacement, install boot policy, and
  verify the resulting rootfs/package database.

Stage 9C adds:

- `validate-arch-boot-contract.sh` — validate deterministic PARTUUID identity,
  one-line Raspberry Pi cmdline policy, fstab/config composition and the exact
  pinned kernel's built-in direct-root prerequisites.

Stage 10 adds:

- `build-archlinuxarm-rootfs.sh` — authenticate the pinned ARM rootfs, build/install
  the real `linux-uconsole` package, explicitly generate target kmod metadata
  with host-side `depmod` after the hook-suppressed cross-architecture pacman
  transaction, and emit the completed target rootfs;
- `build-archlinuxarm-image.sh` — create, populate, validate and compress the
  deterministic partitioned microSD image, including checks that generated
  module dependency/alias metadata survives into the final root filesystem.

## Shared image-building libraries

- `lib/image-partition-filesystems.sh` — distro-neutral helpers that apply a
  target-provided image-layout lock to write the deterministic partition table
  and create/verify the boot and root filesystems. Target-specific image
  identity and geometry remain outside the library.
- `lib/image-rootfs-copy.sh` — distro-neutral helpers that check whether an
  already-integrated rootfs fits the mounted root partition with a
  caller-provided safety margin, then copy the root and boot trees with the
  project's established rsync semantics. Mounting and target-specific rootfs
  validation remain outside the library.
- `lib/image-artifacts.sh` — distro-neutral helper that records the raw image
  checksum, compresses the completed image with the project's established zstd
  settings, validates the compressed stream, and records its checksum. Target
  naming, manifests and artifact-retention policy remain outside the library.

## Shared local/CI image build entry point

Stage 11 adds:

- `build-archlinuxarm.sh` — orchestrate the complete Arch Linux ARM image build from
  a Linux host. GitHub Actions calls it with Docker; local Arch development
  calls the same script with rootful Podman by default. It preserves the
  existing authenticated-rootfs and image-builder contracts and caches a
  completed `linux-uconsole` package by kernel-input hash so post-kernel image
  failures can be retried without recompiling an unchanged kernel.

Local usage is documented in `docs/LOCAL_IMAGE_BUILD.md`.

## Stage 12 baseline capture

Stage 12C adds:

- `capture-release-baseline.sh` — capture the accepted Stage 11 rootfs→final
  package delta from the retained Stage 10 workspace, preserve the exact target
  package payloads and validated `linux-uconsole` package, reacquire and verify
  the pinned rootfs archive, and emit a hashed baseline input bundle under the
  gitignored `out/baselines/` tree;
- `verify-release-baseline-bundle.sh` — verify bundle identity against
  `release-baseline.lock`, validate all file hashes, and prove that every final
  package delta has a preserved package payload.

The capture script is deliberately fail-closed. It refuses to overwrite an
existing baseline bundle and refuses to fall back to live packages when the
accepted Stage 10 workspace no longer contains an exact required payload.

## Stage 12 locked baseline rebuild

Stage 12C2 adds:

- `build-release-baseline.sh` — rebuild the accepted baseline from the
  project-preserved bundle without live package/kernel refreshes. It verifies
  the bundle against `release-baseline.lock`, requires the existing local
  builder image rather than pulling it, disables container networking, reuses
  the accepted `linux-uconsole` package, and requires the reconstructed final
  package name/version inventory to match the accepted inventory exactly.

Locked rebuild output is isolated under `build/locked-rebuild/` and
`out/locked-rebuild/`; it does not overwrite Stage 10 artifacts.

## Stage 12 read-only update checker

Stage 12D adds:

- `check-updates.sh` — verify that the accepted baseline, rootfs lock, kernel
  source lock and `linux-uconsole` PKGBUILD still agree, then query the
  configured Arch Linux ARM rootfs mirror and Raspberry Pi `rpi-6.18.y` branch
  for newer candidates. The checker never edits locks, downloads build
  payloads, changes package databases or updates the repository. It snapshots
  Git status before/after and fails if repository state changes while it runs.

A candidate being available is informational and returns success. Failure to
query an upstream source reliably is distinct from "no update" and returns a
non-zero status.

Stage 12E adds:

- `run-kernel-update-candidate.sh` — host launcher for Stage 12E. It uses the
  already-local Arch `base-devel` builder image, mounts the repository
  read-only, uses host networking for this deliberately online candidate
  container, installs the current cross-build/toolchain packages only inside
  the disposable container, and records builder/toolchain identity.
- `validate-kernel-update-candidate.sh` — validate one explicitly selected
  newer Raspberry Pi Linux commit in an ignored candidate workspace. Host
  invocation automatically delegates to the container launcher. Inside the
  container it stages a candidate-only PKGBUILD, executes the normal
  patch/config `prepare()` path with `--fuzz=0`, builds/applies the CM4/uConsole
  device trees, and proves Git state is unchanged. It intentionally stops
  before a full kernel or image build.

## Stage 12 real kernel candidate build

Stage 12F adds:

- `build-kernel-update-candidate.sh` — require a matching Stage 12E PASS, build
  the real candidate `linux-uconsole` package in the existing local builder
  image, reconstruct accepted userspace from the preserved baseline bundle
  offline, install only the candidate kernel offline, and build a separately
  named candidate image without changing accepted pins;
- `install-kernel-update-candidate.sh` — perform the offline kernel-only package
  replacement inside the reconstructed baseline rootfs using a temporary
  Stage 12F-specific pacman configuration that is removed afterward, remove
  stale generated metadata from the accepted kernel release, regenerate
  candidate module metadata, and require the final userspace inventory to match
  the accepted baseline exactly except for `linux-uconsole`.

Candidate artifacts are written only under ignored `build/update-candidate/`
and `out/update-candidate/`. A successful Stage 12F build does not promote the
candidate; physical regression remains a separate gate.



## Stage 12 promotion

Stage 12H adds:

- `promote-kernel-update-candidate.sh` — atomically promote an exact physically
  validated Stage 12F kernel candidate. It verifies Stage 12F/12G artifact
  identity, derives a new baseline bundle without userspace drift, updates only
  the authoritative kernel/package/baseline locks, audits for stale accepted-
  kernel references, and runs the network-disabled locked rebuild. Failure
  restores the previous accepted locks and removes the unaccepted bundle.

The promotion command intentionally leaves the three promoted tracked lock/
package files uncommitted after success so they can be reviewed before the
final Stage 12H commit. The locked-rebuild image is verification evidence only;
it is not a new physical-validation candidate.

## Artix/OpenRC rootfs composition

- `build-artix-openrc-rootfs.sh` — verify and extract the pinned ARMtix/OpenRC
  rootfs, replace its generic regular/LTS kernel stack with the shared
  `linux-uconsole` package plus the pinned Raspberry Pi support payloads, remove
  stale generic-kernel residue, install shared uConsole rootfs/boot policy, and
  validate the resulting kernel/hardware-integrated rootfs while preserving the
  existing OpenRC init/runlevel state. Service-policy integration and final
  image assembly remain separate later steps.
- `configure-artix-openrc-networking.sh` — install a caller-supplied offline
  NetworkManager package closure into an already integrated Artix rootfs, verify
  the pinned `networkmanager`/`networkmanager-openrc` identities, replace the
  default-runlevel `dhcpcd` service with OpenRC `NetworkManager`, keep standalone
  `wpa_supplicant` disabled, and install the Artix-specific direct
  `/etc/resolv.conf` DNS policy.
- `configure-artix-openrc-bluetooth.sh` — install a caller-supplied offline
  BlueZ package closure into an already integrated Artix rootfs, verify the
  pinned `bluez`/`bluez-utils`/`bluez-openrc` identities, preserve `dbus`, and
  enable only the OpenRC `bluetoothd` service in the default runlevel.
- `configure-artix-openrc-elogind.sh` — preserve the pinned ARMtix rootfs
  `elogind`/`elogind-openrc` installation and native OpenRC boot-runlevel
  service, then install only the uConsole elogind drop-in that ignores normal
  power-button presses while leaving other elogind policy at upstream defaults.
- `configure-artix-openrc-runtime.sh` — replace the stock ARMtix `ntp` /
  `ntp-openrc` time-sync stack with the pinned `chrony` / `chrony-openrc`
  runtime closure; install pinned `evtest`; enable the native OpenRC
  `uconsole-brightness-keys` service; replace RTC-dependent `hwclock` with
  OpenRC `swclock`; install the RTC-less chrony client policy plus the
  NetworkManager-to-chrony dispatcher bridge; and enable native OpenRC `chrony`
  in a non-blocking, network-independent startup mode so it can
  synchronize after connectivity appears on a fresh image.
- `finalize-artix-openrc-rootfs.sh` — verify the completed OpenRC service
  policy, install the target-specific deterministic `cmdline.txt` and
  `/etc/fstab`, and require the complete OpenRC runlevel graph to remain
  unchanged.
- `build-artix-openrc-image.sh` — assemble a finalized Artix rootfs into the
  deterministic two-partition microSD image using the shared partition,
  rootfs-copy, compression and checksum helpers; validate the populated image
  before filesystem checks and emit the target manifest/checksums/`.img.zst`.
- `build-artix-openrc.sh` — host orchestrator for the complete Artix image
  path. It accepts exact caller-supplied kernel/Raspberry Pi payloads plus
  offline NetworkManager, BlueZ and runtime package closures, runs all Artix
  rootfs integration layers in order, finalizes boot identity, and invokes the image
  builder. Package acquisition remains separate from deterministic assembly.
- `verify-artix-openrc-baseline-bundle.sh` — verify the accepted external
  Artix baseline bundle against `image/artix-openrc/release-baseline.lock`,
  including the exact payload file set, SHA-256 identities, rootfs identity,
  package architectures and primary package metadata.
- `prepare-artix-openrc-release-baseline.sh` — for a fresh clone, download the
  exact deterministic GitHub Release archive recorded by the Artix baseline
  lock, verify it before extraction, verify the extracted bundle, and acquire
  the builder image by immutable registry digest. This is the only
  network-enabled preparation step for the accepted locked rebuild.
- `build-artix-openrc-release-baseline.sh` — perform the accepted Artix locked
  rebuild from that bundle using the exact locally-present validated builder
  image, with container networking disabled and no live package refresh, rootfs
  download, or builder-image pull. It emits the normal validated Artix image
  artifacts plus a final package inventory for output-side comparison.
