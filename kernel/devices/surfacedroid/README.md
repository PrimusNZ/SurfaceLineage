# devices/surfacedroid

Kleaf mixed build of the Surface vendor modules on top of the x86_64 GKI.

- `surface-6.18.config`: linux-surface `configs/surface-6.18.config` with these lines removed:
  - `CONFIG_VIDEO_IPU3_IMGU=m`: staging driver that does not stick, and Kleaf fails on lines that do not stick.
  - `CONFIG_SCSI_UFSHCD=m`, `CONFIG_SCSI_UFSHCD_PCI=m`: the GKI already builds these in (`=y`),
    so a vendor-module copy would duplicate the built-in driver.
- `surface-sp3.fragment`: Surface Pro 3 hardware options, applied after the linux-surface config.
- `BUILD.bazel`: `surfacedroid_x86_64` (vendor modules), `surfacedroid_x86_64_abi` (KMI symbol list),
  and `surfacedroid_x86_64_dist`.

Options the GKI builds in (`=y`) must not be set to `=m` here.
