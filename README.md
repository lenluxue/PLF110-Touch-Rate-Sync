# PLF110 Touch Rate Sync

[English](README.md) | [简体中文](README.zh-CN.md) | [Changelog](changelog.md)

![PLF110 Touch-Rate-Sync](assets/IMG_20261003_094440.webp)

Systemless touch report-rate sync module for OnePlus PLF110 / Synaptics S3910.
It uses the existing Binder touch interface and does not modify partitions or
files under `/system`, `/vendor`, or `/odm`.

## Device requirement

The service validates `ro.product.model`, `ro.product.vendor.model`,
`ro.product.device`, and `ro.boot.prjname` before starting. The defaults are
`ALLOWED_MODELS="PLF110"` and `ALLOWED_PROJECTS="24825"`. A mismatched device
causes the service to exit without writing the touch node.

## Features

- Polls display refresh rate every 3 seconds, falling back to `dumpsys display`
  when the display service command fails. The module applies to all apps while
  the screen is on; there is no app whitelist.
- Writes the touch report rate when the live value differs from the target.
- Reads the live report rate every 1.5 seconds and reapplies the target if it
  is replaced by another service.
- Runs with KernelSU's BusyBox standalone shell and uses built-in rate parsing
  to reduce short-lived subprocesses.
- Verifies every write by reading the value back.
- Restores the default value when the screen is off, the module is disabled,
  or the daemon exits.
- Treats a failed restore write as pending work and retries it on later
  watchdog passes instead of assuming the restore succeeded.
- Validates configured intervals, rates and fallback modes before use, with
  safe defaults and a log warning for invalid values.
- Uses explicit paths for `timeout`, validates the PID before uninstalling, and
  builds ZIP files into a fresh temporary archive before replacing the output.
- The Action button opens a volume-key menu (volume up/down move, power key
  confirms) for selecting touch-rate modes or building the diagnostic package.

## v1.0.10 all-app mode

The optional `apps.txt` whitelist and the foreground-app query were removed.
The module now always applies to every app while the screen is on. The
`ONLY_FOR_LISTED_APPS` and `APP_LIST_FILE` configuration keys no longer exist,
and `apps.txt` is no longer packaged.

## v1.0.11

The module description shown by KernelSU was shortened to a user-facing summary.

## v1.0.9 Action menu

The Action button now opens an interactive menu:

- Volume up / volume down move the selection.
- The power key confirms the selection.
- `2.5×` keeps the existing `RATE_MAP` baseline (current behavior).
- `2×` and `1.5×` snap `refresh × multiplier` to the supported node rates.
- `原厂` restores `RESTORE_RATE` (default 0) and stops forcing a higher rate.
- `全局 360` forces raw 360 while the module is active.
- `打包诊断包` runs the diagnostic collector.
- `退出` leaves the menu without changing the mode.

The selected mode is stored in `/data/adb/touch_rate_sync/mode` and read by the
daemon on each poll, so it survives reboots. The regression tests pass
**32 mapping assertions + 6 action-menu assertions** under dash and BusyBox ash.

## v1.0.8 changes and validation

This release fixes and hardens the daemon:

- A failed restore write is no longer recorded as applied; later watchdog
  passes retry it. Exit restoration now uses the same write/read-back
  verification path.
- Configuration values are validated at startup, with safe defaults and log
  warnings for invalid values. BusyBox ash-incompatible `10#` arithmetic was
  removed.
- Display refresh-rate polling falls back to `dumpsys display` when
  `cmd display get-displays` fails.
- Binder readiness and touch commands use explicit `/system/bin/timeout`;
  uninstall verifies that the PID really belongs to this module's daemon.
- Diagnostics use a PID-unique temporary directory and clean it on exit;
  `/dev/tcm_hbp*` nodes are expanded correctly.
- Builds use a temporary ZIP that replaces the output only after success.
  The pure mapping/parsing helpers have a regression test.

`sh tests/rate_logic_test.sh` passes **32 assertions** under both dash and
BusyBox ash. On a PLF110, an isolated-state run verified 60/90/120Hz mapping,
120Hz → raw 288 synchronization, and exit restoration to raw 0. A separate
DRY_RUN with `cmd` hidden verified the `dumpsys display` fallback at 120Hz.
Live 144Hz, actual screen-off transitions, ZIP reinstall and reboot
persistence remain untested.

## v1.0.7 implementation and validation

The optimization targets subprocess creation rather than hiding activity by
extending polling intervals. The daemon uses KernelSU's BusyBox standalone shell,
parses the HIDL readback and first display record with shell built-ins.
Existing write
verification, retry, device gating, single-instance locking and exit restoration
remain in place. `/system/bin/timeout` is explicit to preserve timeout behavior.

On 2026-11-01, short consecutive samples on the same PLF110 setup measured daemon
CPU time including reaped children at approximately **17.9% → 2.22% of one core**
(12.57s before, 12.59s after, about 88% lower). Both samples used 3s display polling
and 1.5s readback, matching the installed configuration; the older repository
v1.0.5 default was 10s readback. This is not a universal performance guarantee or
proof that every CPU 0–3 `cycles` fluctuation comes from this module.

Validation covered 66 fixture assertions, actual-shell syntax checks, live
120Hz/raw 288 readback, single-instance startup and graceful exit restoring raw 0.
Fixtures also covered 144/90/60Hz mapping, listed-app filtering and off-screen
restore targets. Live 144Hz gaming, screen-off transitions, ZIP reinstall and
reboot persistence have not been tested for this release. `effective_target` is a
configured label, not a physical touch-sampling-rate measurement.

## Rate map

| Display refresh | Touch report rate | Notes |
|---:|---:|---|
| 30Hz | 120Hz | Lowest available rate |
| 60Hz | 120Hz | |
| 90Hz | 180Hz | |
| 120Hz | 300Hz | Writes raw value 288; platform maps 288 to 300 |
| 144Hz | 320Hz | Writes raw value 360; effective label is 320Hz |

The S3910 driver accepts `120/180/240/288/360` only. Edit `RATE_MAP` in
`config.conf` to change the mapping. `EFFECTIVE_RATE_MAP` supplies display
labels for raw controller values, such as `120:288:300` and `144:360:320`.

## Install

Version `v1.0.11` is a **KernelSU-only** release. It requires an executable
`/data/adb/ksu/bin/busybox`; missing BusyBox causes startup to fail explicitly.
Magisk is not supported by this release.

Install the release zip with KernelSU and reboot. The module ID is
`plf110_touch_rate_sync`, matching the currently tested module.
KernelSU can check future updates from the repository's `update.json`.

**Do not keep the old `touch_rate_sync` module installed alongside this one.**
Its ID differs, so this release does not automatically replace it. Back up any
custom configuration, uninstall the old module in your manager and reboot before
installing this release. Both IDs use the same runtime PID/lock directory.

Manual start and stop:

```sh
sh /data/adb/modules/plf110_touch_rate_sync/service.sh
kill "$(cat /data/adb/touch_rate_sync/pid)"
```

## Configuration

Edit `/data/adb/modules/plf110_touch_rate_sync/config.conf`:

- `POLL_INTERVAL`: refresh-rate polling interval, integer seconds.
- `WATCHDOG_INTERVAL`: report-rate readback interval, default 1.5 seconds.
- `RATE_MAP`: refresh-rate to report-rate mapping.
- `FALLBACK`: fallback for unmapped refresh rates.
- `DRY_RUN=1`: log intended changes without writing.
- `RESTORE_RATE`: value used when inactive, default `0`.
- `ALLOWED_MODELS`: accepted device model names, default `PLF110`.
- `ALLOWED_PROJECTS`: accepted project ids, default `24825`.

## Runtime files

- Status: `/data/adb/touch_rate_sync/status`
- Log: `/data/adb/touch_rate_sync/daemon.log`
- PID: `/data/adb/touch_rate_sync/pid`
- Mode: `/data/adb/touch_rate_sync/mode`

The module Action button shows the current status and opens the volume-key mode menu; choose
`打包诊断包` to create a read-only diagnostic archive, preferably under `/sdcard/Download`.
It collects module, touch, display, and relevant log information without writing the touch node
or collecting account tokens/full system properties.
Each diagnostic run uses a unique temporary directory and removes it on exit, so concurrent
Action presses do not overwrite each other.

## Build

```sh
./build.sh
```

The script creates `PLF110-Touch-Rate-Sync-<version>.zip` from the module files.

Regression test for the pure rate-mapping helpers:

```sh
sh tests/rate_logic_test.sh
sh tests/action_menu_test.sh
```

## Notes

- Higher touch report rates can increase touch-controller power use and heat.
- The module is device-specific to PLF110 / S3910.

## License

MIT
