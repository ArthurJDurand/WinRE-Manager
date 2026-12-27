# WinRE Manager

Repair the **Windows Recovery Environment (Windows RE or WinRE)** on Windows 10 and 11. If Reset this PC says **“Could not find the recovery environment”** or `reagentc /enable` says **“The Windows RE image was not found”**, start here.

[![Windows checks](https://github.com/ArthurJDurand/WinRE-Manager/actions/workflows/validate.yml/badge.svg?branch=main)](https://github.com/ArthurJDurand/WinRE-Manager/actions/workflows/validate.yml)
[![Release](https://img.shields.io/github/v/release/ArthurJDurand/WinRE-Manager?label=stable)](https://github.com/ArthurJDurand/WinRE-Manager/releases/latest)
[![MIT license](https://img.shields.io/badge/license-MIT-16715c)](LICENSE)
[![Sponsor](https://img.shields.io/badge/Sponsor-%E2%99%A5-b32962)](https://github.com/sponsors/ArthurJDurand)

**[Download v50 patch 5 (ZIP)](https://github.com/ArthurJDurand/WinRE-Manager/archive/refs/tags/v50.5.zip)** · [Find your error](https://arthurjdurand.github.io/WinRE-Manager/) · [Deploy to a fleet](docs/deployment.md) · [Test results](docs/testing.md#v50-patch-5-validation)

[Windows RE](https://support.microsoft.com/en-us/windows/experience/backup-recovery/windows-recovery-environment) provides tools such as Startup Repair and Reset this PC through Advanced startup. WinRE Manager repairs those tools **from a running copy of Windows**. It does not start a reset or reinstall Windows. If your PC cannot reach the desktop, start with [Microsoft’s recovery options](https://support.microsoft.com/en-us/windows/experience/backup-recovery/recovery-options-in-windows).

## Just want to fix WinRE on your PC?

You need a Windows 10 or 11 **x64** PC and administrator access. No PowerShell commands are needed. On a work or school PC, check with your IT team first.

1. **Open the menu.** [Download the ZIP](https://github.com/ArthurJDurand/WinRE-Manager/archive/refs/tags/v50.5.zip), right-click it and choose **Extract All**. Open the extracted folder, then `scripts`. Double-click **`WinRE-Manager.cmd`**. Keep the files together.
2. **Check your PC.** Press **2** for **Test harness**. Follow the prompt to open the administrator window. In that second menu, type **1** and press **Enter** for **System diagnostic**. Read the results. Press **Enter**, then type **Q** and press **Enter**. Answer the cleanup prompt if it appears.
3. **Preview the repair.** Back at the main menu, press **3** for **Preview plan (DryRun)**. If WinRE is healthy and you have no symptoms, stop here. If a check fails or the preview says it would defer, [look up the message](docs/troubleshooting.md#find-your-symptom) before continuing.

Only approve Windows prompts for files you trust. If Windows blocks the download or you are unsure of its source, stop and verify it against the [official release](https://github.com/ArthurJDurand/WinRE-Manager/releases/tag/v50.5).

## Before you run a live repair

> **Back up your files and keep your BitLocker recovery key accessible off this PC.** Repair can resize partitions and replace recovery storage. Even a quick run can delete recovery partitions of **2 GiB or less on other eligible internal disks** without a second prompt. If you need those partitions, stop and [check which disks are affected](docs/recovery-partition.md#step-7--stray-recovery-partition-cleanup).

Use stable power and close other disk management and backup tools. A preview can write logs and fetch metadata. It cannot predict the final partition layout, guarantee that a shrink will succeed or prove that WinRE will boot.

1. **Press 1 in the main menu** to save the current recovery image. Choose another drive if possible. The default is `C:\Backup\WindowsRE`. This saves the recovery image only. If it is missing or unreadable, [check the backup error](docs/troubleshooting.md#the-backup-action-failed-v49) and arrange a separate recovery option first.
2. **Press 7 only when ready.** Read the warning, type **RUN** and press **Enter**. Approve the administrator prompt and let the run finish. Do not interrupt it.
3. **Read the result.** Press **4** in the main menu to see the recent log. Follow the next action in the summary. Restart if asked, then check again. The diagnostic should show Windows RE **Enabled** with a recovery location. This confirms registration. Only a recovery boot tests whether it starts.

If a repair stops partway through, **keep the pending files**. WinRE can be unavailable after its old partition is deleted. [Follow the interrupted repair guide](docs/troubleshooting.md#a-pending-deployment-needs-review-v50-patch-5) before retrying, restoring or downgrading.

## What WinRE Manager fixes

| Symptom | What to check |
|---|---|
| “Windows could not find the recovery environment”, missing `winre.wim` or Windows RE disabled | [Image location and registration](docs/troubleshooting.md#the-machine-has-no-recovery-partition-and-winre-is-disabled) |
| Windows Update error `0x80070643` on a WinRE update such as the former KB5034441 | [Recovery partition size and free space](docs/recovery-partition.md#two-thresholds). This code has other causes too. |
| WinRE will not enable because of BitLocker | [Recovery volume encryption](docs/troubleshooting.md#target-recovery-partition-could-not-be-made-unencrypted). Keep OS protection in place. |
| Startup Repair cannot see the Windows drive, or input devices fail only in recovery | [Storage, Intel VMD and OEM drivers](docs/driver-injection.md). A missing driver is one possible cause. |

## How it works

![Repair checks the image and partition. It can keep a healthy setup, enable a ready image, or prepare and verify a deployment. A blocked repair needs review.](docs/assets/repair-paths.svg)

A layout repair can move a usable image without changing its bytes. When servicing is needed, the manager can rebuild the image and add matching drivers. It records preserved third-party images separately from images it owns. [How Repair makes the decision](docs/architecture.md#the-pipeline)

### Safety by design

The preferred location is a dedicated, unencrypted recovery partition on the Windows disk. The manager can decrypt the selected recovery volume. It does **not** change the Windows volume’s BitLocker state. A temporary `OS-FALLBACK` requires an actual creation failure, a fully decrypted Windows volume and further safety checks. Treat it as a warning.

Partition replacement is **not atomic**. The manager stages a verified image and a record of the operation before changing the layout. A temporary scheduled task can resume Repair after interruption. If staging or task registration fails, automatic recovery may be unavailable. [Recovery and failure limits](docs/architecture.md#safe-layout-repair-and-interrupted-deployment-v50-patch-5) · [Security model](SECURITY.md)

## Requirements

- Windows 10 (build 19041 or later) or Windows 11 on x64, after Windows setup finishes. Repair refuses x86, ARM64 and unresolved architectures.
- Windows PowerShell 5.1 for the menu. Direct script use also supports PowerShell 7 on Windows. Run production actions as administrator or SYSTEM.
- For a fresh rebuild, allow at least 3 GiB free for the servicing workspace, plus space on the Windows volume for the protected image and room for any required partition changes. [Space checks](docs/recovery-partition.md)
- Internet access for default downloads, or [internal mirrors](docs/self-hosting.md). Install [7-Zip](https://www.7-zip.org/) in its default location for extraction. The manager can attempt installation with `winget`.
- Ordinary virtual machines can repair their own OS disk. Native VHD/VHDX boot with another nonvirtual disk and indeterminate storage topologies can trigger a [safety refusal](docs/troubleshooting.md#the-script-refused-to-run-because-the-os-volume-is-on-a-native-boot-vhdx-v49).

## Advanced usage

### Direct PowerShell invocation

From the extracted project root, use an elevated PowerShell window to preview Repair.

```powershell
powershell.exe -NoProfile -File .\scripts\WinRE.ps1 -DryRun
```

### Reading a dry run

A full-update preview stops before preparing the image. It reports planned stages without proving driver compatibility, final image size or placement. A pending deployment takes precedence over ordinary servicing. [Preview limits and diagnostics](docs/testing.md)

### Backup and restore actions

```powershell
powershell.exe -NoProfile -File .\scripts\WinRE.ps1 -Action Backup -BackupPath "D:\WinRE-Backups"
```

Substitute your destination. For Restore, choose main menu **8** and select the timestamped folder containing `winre.wim`. A usable registered destination must already exist. If the image matches, Restore can return success even when WinRE is disabled. Use Repair for registration or layout issues. **C** removes selected old backups after confirmation. [Restore troubleshooting](docs/troubleshooting.md#the-restore-action-failed-v49)

For automation, replace the example path with the **specific backup folder** you verified. Restore replaces the current recovery image when its contents differ.

```powershell
powershell.exe -NoProfile -File .\scripts\WinRE.ps1 -Action Restore -BackupPath "D:\WinRE-Backups\<timestamp>"
```

### Fleet deployment

Pilot first, then deploy as SYSTEM via a scheduled task, Intune or RMM. Main menu **5** installs automatic maintenance from a protected local copy. **6** removes the task and leaves that copy in place. Updating the extracted download alone does not update the installed copy. [Deployment](docs/deployment.md) · [Self-hosting](docs/self-hosting.md) · [State and retries](docs/state-and-idempotency.md)

### Exit codes

| Production code | Next step |
|---|---|
| **0** · Success | Check which action completed. A preview does not perform Repair. |
| **1** · Restart required | Restart, then verify registration. |
| **2** · Warning | Read the reason. A preserved image can be verified, or work may still be pending. |
| **3** · Fatal | Stop automated retries and inspect the log and recovery material. |

[Full exit-code guide](docs/exit-codes.md) · [Troubleshooting](docs/troubleshooting.md) · [All documentation](https://arthurjdurand.github.io/WinRE-Manager/)

## Release and validation

[**v50 patch 5**](https://github.com/ArthurJDurand/WinRE-Manager/releases/tag/v50.5) ships with diagnostic harness **v40**. The deployment identity recipe is unchanged, so the patch alone does not force a fleet-wide rebuild. Inadequate layouts can still trigger repair.

- [Windows CI](https://github.com/ArthurJDurand/WinRE-Manager/actions/workflows/validate.yml) runs **514 isolated checks in 11 suites** on each of Windows PowerShell 5.1 and PowerShell 7.
- [Field evidence](docs/testing.md#v50-patch-5-validation) covers **ten physical PCs** across multiple source snapshots. The [Hyper-V record](docs/testing.md#recorded-hyper-v-validation) covers a real recovery boot, failures after partition deletion, automatic resume and image preservation. It identifies exactly what ran and what remains untested.
- The [changelog](CHANGELOG.md) contains release entries from v41 and a summary of v27–v40.

## Contributing and support

[Ask a question](https://github.com/ArthurJDurand/WinRE-Manager/discussions) · [Report a bug](https://github.com/ArthurJDurand/WinRE-Manager/issues/new/choose) · [Contribute](CONTRIBUTING.md) · [Code of conduct](CODE_OF_CONDUCT.md) · [Sponsor](https://github.com/sponsors/ArthurJDurand)

Remove personal information, identifiers, keys and credentials from logs before sharing. [Report security issues privately](SECURITY.md).

## License

[MIT](LICENSE) covers WinRE Manager. Windows images and third-party driver packages retain their own licensing terms.
