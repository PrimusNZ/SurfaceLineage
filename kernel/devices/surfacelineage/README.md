# devices/surfacelineage

Builds the Surface vendor modules on top of the x86_64 GKI, using Kleaf. `scripts/kernel-apply.sh` copies
this folder into the kernel source tree.

- `surface-6.18.config`: linux-surface `configs/surface-6.18.config` with these lines removed:
  - `CONFIG_VIDEO_IPU3_IMGU=m`: a staging driver that needs `CONFIG_STAGING_MEDIA`. The `.fragment` file sets
    both.
  - `CONFIG_SCSI_UFSHCD=m`, `CONFIG_SCSI_UFSHCD_PCI=m`: the GKI already builds these in (`=y`),
    so a vendor-module copy would duplicate the built-in driver.
- The `.fragment` file: hardware options for the supported device, applied after the linux-surface config.
- `BUILD.bazel`: the vendor module list and the build targets `surfacelineage_x86_64` (vendor modules),
  `surfacelineage_x86_64_abi` (KMI symbol list) and `surfacelineage_x86_64_dist` (output files).

Options the GKI builds in (`=y`) must not be set to `=m` here. After changing the options, run
`scripts/kernel-update-kmi.sh` to update the module list and symbol list.
