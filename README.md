<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/images/uconsole-archlinuxarm.jpg" alt="ClockworkPi uConsole running Arch Linux ARM" width="100%">
    </td>
    <td width="50%" align="center">
      <img src="docs/images/uconsole-artix-openrc.jpg" alt="ClockworkPi uConsole running Artix Linux with OpenRC" width="100%">
    </td>
  </tr>
  <tr>
    <td align="center"><strong>Arch Linux ARM</strong></td>
    <td align="center"><strong>Artix Linux / OpenRC</strong></td>
  </tr>
</table>

# uConsole Arch/Artix CM4

Reproducible Linux images for the ClockworkPi uConsole with a Raspberry Pi
Compute Module 4 Lite.

The project currently provides two supported, physically validated image
targets:

- **Arch Linux ARM** with systemd;
- **Artix Linux** with OpenRC.

Both targets use the same distro-neutral uConsole kernel, device-tree, Raspberry
Pi boot policy and hardware-support layer. Distro- and init-specific userspace
integration remains separate.

## Supported hardware

The validated hardware target is:

- ClockworkPi uConsole;
- Raspberry Pi CM4 Lite (`104000`, no eMMC);
- original/2024 uConsole display revision;
- microSD boot/storage;
- console-only userspace.

## Supported image targets

| Target | Init system | Image directory | Status |
| --- | --- | --- | --- |
| Arch Linux ARM | systemd | `image/archlinuxarm/` | Physically validated and released |
| Artix Linux | OpenRC | `image/artix-openrc/` | Physically validated and released |

Shared distro-neutral kernel, boot and hardware policy lives under
`image/shared/`.

The Artix target uses the audited ARMtix aarch64 OpenRC rootfs as its bootstrap
userspace. ARMtix is an upstream implementation/provenance detail; the public
image target is **Artix Linux / OpenRC**.

`main` is the stable branch for both supported targets.

## Shared hardware support

The project uses the official Raspberry Pi `rpi-6.18.y` kernel lineage plus a
small auditable uConsole-specific delta:

1. CWU50 display panel support;
2. OCP8178 backlight support;
3. uConsole CM4 device-tree overlay;
4. minimal AXP20x/AXP221 battery support delta;
5. headphone/speaker amplifier switching.

The same shared `linux-uconsole` kernel and hardware layer is consumed by both
image targets.

## Physical validation

Both released targets have been tested on physical uConsole CM4 hardware, but
their validation histories are recorded independently rather than treating one
target's test result as proof for the other.

### Arch Linux ARM

The accepted Arch image was physically validated for:

- boot and display;
- console and keyboard input;
- brightness controls;
- Wi-Fi and DNS;
- package management;
- Bluetooth discovery;
- USB storage;
- battery reporting;
- speaker/headphone audio and live switching;
- power-button policy;
- reboot and shutdown.

### Artix Linux / OpenRC

The accepted Artix image was physically validated for:

- boot and console operation;
- Wi-Fi, DHCP and DNS through NetworkManager;
- Bluetooth;
- battery and charging;
- power-button handling through elogind;
- analog audio and headphone switching;
- brightness keys;
- RTC-less clock persistence through OpenRC `swclock`;
- automatic Chrony synchronization after networking becomes available;
- clean power-off.

## Accepted Arch Linux ARM baseline

The Arch Linux ARM target is the original stable project target and was
physically validated through the Stage 12 release process.

```text
baseline_id=archlinuxarm-stage12h-2026-11-22
rootfs_release=2026.08
kernel_release=6.18.64-1-uconsole
rpi_linux_commit=a40f735325391b1705161b07f36ed45e1bf04521
kernel_package_sha256=e4eb51edf12d7022ee96a5599ac7643dc665afd02aad1ecdd074c3e108674206
image_raw_sha256=a2daeb466eae193917da5405adf52d60cadb55d029278502c407bbedd4aa0212
image_compressed_sha256=d90cf0db8862d301a1f0ba012284cd4ad862d2c11c9603b0369ee66cef0ccc19
final_inventory_sha256=151fd2dcead053dd748b3d6b3993f776df786ca40510bb41f43592be2c629666
```

The compressed image identified by

```text
d90cf0db8862d301a1f0ba012284cd4ad862d2c11c9603b0369ee66cef0ccc19
```

is the exact Stage 12F image that passed the Stage 12G physical regression and
was promoted by Stage 12H.

A later locked rebuild reproduced the accepted package inventory but does not
replace the physically tested image as the release artifact.

## Accepted Artix Linux / OpenRC baseline

The Artix/OpenRC target was independently built and physically validated on the
same uConsole hardware.

```text
baseline_id=artix-openrc-20260921-96e779d
rootfs_release=20260921
kernel_release=6.18.64-1-uconsole
kernel_package_sha256=e4eb51edf12d7022ee96a5599ac7643dc665afd02aad1ecdd074c3e108674206
image_raw_sha256=0dce7ad0e159b97ae2e9337e3ac7c50667af147c260a182bc6d9320596abb930
image_compressed_sha256=19021d46a49015d0df01b993ce08c68dd9e555e7b9e002e9cdeae33c6f2625cf
final_inventory_sha256=9f3f2a13fa5d79b56c0bcfcb7ad5335a0b0cd2bb01bdf46a5c18230a3582597e
```

The compressed image identified by

```text
19021d46a49015d0df01b993ce08c68dd9e555e7b9e002e9cdeae33c6f2625cf
```

is the exact Artix image that passed physical validation.

The accepted Artix baseline was also rebuilt from its preserved rootfs and
package inputs with container networking disabled and no live package refresh or
rootfs download. The final installed-package inventory matched the accepted
baseline exactly.

As with Arch, the locked-rebuild image is reproducibility evidence and does not
replace the physically tested release image.

## First login

The project does not replace the accounts inherited from either pinned upstream
rootfs.

### Arch Linux ARM

```text
user: alarm
password: alarm

root password: root
```

### Artix Linux / OpenRC

```text
user: armtix
password: armtix

root password: armtix
```

The Artix credentials are inherited from the pinned ARMtix OpenRC rootfs; the
uConsole Artix build does not modify the target account/password database.

**Change the default credentials immediately after first login.**

## Releases

### v1.1.0

`v1.1.0` is the first release that presents both supported image targets
together.

#### Arch Linux ARM

```text
uconsole-archlinuxarm-v1.0.0-cm4.img.zst
SHA-256 d90cf0db8862d301a1f0ba012284cd4ad862d2c11c9603b0369ee66cef0ccc19
```

The Arch image itself is unchanged from `v1.0.0` and is included again in the
`v1.1.0` release for convenience, so the latest release contains both supported
targets.

#### Artix Linux / OpenRC

```text
uconsole-artix-openrc-v1.1.0-cm4.img.zst
SHA-256 19021d46a49015d0df01b993ce08c68dd9e555e7b9e002e9cdeae33c6f2625cf
```

Published image files are the exact physically validated artifacts. They are not
rebuilt or recompressed merely for publication.

### v1.0.0

`v1.0.0` introduced the first stable public image, the physically validated Arch
Linux ARM target. The same Arch image is carried forward unchanged in the
`v1.1.0` release.

## Flashing

The flashing procedure is the same for either target.

Replace `/path/to/image.img.zst` with the selected release image and `/dev/sdX`
with the **whole microSD device**, not a partition.

**The target device is overwritten completely.**

```sh
zstd -dc /path/to/image.img.zst \
  | sudo dd of=/dev/sdX bs=16M iflag=fullblock oflag=direct,sync status=progress
sudo blockdev --flushbufs /dev/sdX
```

## Building

The shared kernel and hardware inputs are used by both targets, while complete
userspace/image construction remains target-specific.

### Arch Linux ARM

The complete local Arch build entry point is:

```sh
bash ./scripts/build-archlinuxarm.sh
```

Local Arch artifacts are written under `out/archlinuxarm/` by default.

See `docs/LOCAL_IMAGE_BUILD.md` and `image/archlinuxarm/README.md` for the Arch
build and maintenance details.

### Artix Linux / OpenRC

The complete Artix assembly entry point is:

```text
scripts/build-artix-openrc.sh \
  /path/to/linux-uconsole.pkg.tar.zst \
  /path/to/firmware-raspberrypi.pkg.tar.xz \
  /path/to/raspberrypi-bootloader.pkg.tar.xz \
  /path/to/networkmanager-package-closure \
  /path/to/bluez-package-closure \
  /path/to/runtime-package-closure
```

The Artix build deliberately takes exact package closures as inputs rather than
silently resolving or substituting package versions.

See `image/artix-openrc/README.md` for the Artix rootfs, OpenRC integration,
image assembly and locked-baseline workflow.

## Reproducibility and update policy

This repository is a build recipe rather than a permanently forked Linux source
tree. Authoritative source, package and release identities are recorded in
repository locks.

The two targets share the same hardware/kernel layer but maintain independent
userspace inputs, image identities and accepted reproducibility baselines.

### Arch Linux ARM

The Arch maintenance workflow defines:

- `locked-rebuild` — reconstruct the accepted baseline from preserved inputs
  without a live package or kernel refresh;
- `update-candidate` — deliberately evaluate newer upstream inputs without
  changing the accepted baseline until the candidate has passed compatibility,
  image-build, physical-validation and explicit-promotion gates.

See `docs/STAGE12_UPDATE_REBUILD.md` for the full Arch maintenance contract.

### Artix Linux / OpenRC

The accepted Artix release baseline is reconstructed from its preserved ARMtix
rootfs and exact package closure using the pinned builder identity. The locked
rebuild runs with networking disabled and does not perform live package refreshes
or rootfs downloads.

See `image/artix-openrc/README.md` for the Artix baseline and rebuild contract.

For both targets, byte-identical disk-image output across independent rebuilds is
not required. The reproducibility contract is based on accepted inputs,
installed-package identity/inventory, image validation and preservation of the
physically tested release artifact.

## Repository layout

```text
image/
├── shared/          # distro-neutral kernel, boot and hardware policy
├── archlinuxarm/    # Arch Linux ARM / systemd target
└── artix-openrc/    # Artix Linux / OpenRC target
```

Key documentation:

- `image/shared/README.md` — shared hardware and image policy;
- `image/archlinuxarm/README.md` — Arch Linux ARM target;
- `image/artix-openrc/README.md` — Artix Linux / OpenRC target;
- `docs/LOCAL_IMAGE_BUILD.md` — local Arch build workflow;
- `docs/STAGE12_UPDATE_REBUILD.md` — accepted Arch maintenance/rebuild contract;
- `docs/UCONSOLE_ARCH_PROJECT_HANDOFF.md` — project implementation and
  validation history.

## License

The repository contains material under more than one license. The root MIT
license is the default for project-authored material without a more specific
notice; kernel-facing files and fetched third-party sources retain their
explicit/upstream licenses. See `LICENSING.md`.
