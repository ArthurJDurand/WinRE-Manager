---
title: "Troubleshoot Windows RE, reagentc errors and interrupted repairs"
description: "Diagnose WinRE Manager warnings and failures using logs, exit codes, recovery status and safe next steps for interrupted deployments."
---

# Troubleshooting

If **Reset this PC** says **“Could not find the recovery environment”**, start by checking whether Windows can find its recovery tools. If a repair stopped partway through, check for a pending deployment first.

## Find your symptom

| What you see | Where to start |
|---|---|
| **Windows could not find the recovery environment**, **The Windows RE image was not found**, or `Windows RE status: Disabled` | Check [registration and recovery storage](#the-machine-has-no-recovery-partition-and-winre-is-disabled). Disabled alone does not mean the partition is missing. |
| `reagentc /enable` fails | Check the [target volume and BitLocker](#target-recovery-partition-could-not-be-made-unencrypted), [Windows setup state](#the-machine-is-in-audit-mode--oobe--sysprep) or [repeated enable failures](#reagentc-enable-keeps-failing-on-the-enable-only-path). |
| Windows Update shows `0x80070643` | Check which update failed. For a WinRE update, check [recovery partition space](#the-destructive-replacement-was-deferred-before-partition-deletion-v45-patch-1-v46-patch-2-and-v47-patch-1-added-reasons). The code alone cannot identify the cause. Microsoft moved the retired Windows 10 KB5034441 guidance to [KB5042320](https://support.microsoft.com/en-us/servicing/os/windows/2024/01/kb5042320-windows-recovery-environment-update-for-windows-10-version-21h2-and-22h2-january-9-2024). |
| WinRE starts but cannot see the Windows drive | Check the [storage controller and driver match](#the-pre-deployment-storage-applicability-gate-refused-the-candidate-v49). Startup Repair can also fail for unrelated reasons. |
| A repair was interrupted, a partition disappeared or the summary says `PENDING DEPLOYMENT` | Keep the recovery files and follow [pending deployment recovery](#a-pending-deployment-needs-review-v50-patch-5). |
| Backup or Restore stopped | Check [Backup](#the-backup-action-failed-v49) or [Restore](#the-restore-action-failed-v49). |

## How to use this document

1. **Inspect first.** In `WinRE-Manager.cmd`, choose **2**. Approve the administrator prompt, then choose **1** in the test harness for the system diagnostic. **Q** exits the harness. In the launcher, **3** previews Repair. A preview cannot test a real partition resize or recovery boot.
2. **If you already ran the manager**, choose **4** in the launcher. Look for the latest `WINRE MANAGER RUN SUMMARY` and read `Decision`, `Why` and `Next action`. Check the [exit code](exit-codes.md) and the preceding lines for the first specific error. A warning can mean useful work completed or a safety check stopped it.
3. **Before live repair**, save a separate backup of your files and locate your BitLocker recovery key if encryption is enabled. Read the [safety precautions](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/README.md). If you cannot identify a disk, partition or image, stop and get help.
4. **If nothing matches**, see [Reporting a bug](#reporting-a-bug). Remove identifying details and secrets before sharing logs.

## How to read the log

The manager appends to `C:\ProgramData\OEM\Logs\WinRE-Manager.log`. A typical line starts with a timestamp and `[INFO]`, `[WARN]` or `[ERROR]`. Previews use `[DRYRUN-…]`. The separate diagnostic log is `%TEMP%\WinRE-TestHarness.log` in the account running the harness.

Look for `WinRE Manager Started` and the version to separate runs. An elevation refusal may precede the banner. An interruption can leave the log without a summary. An empty work list alone cannot rule out partition changes.

A run may show the registered Windows RE version, `Source WIM build` or `Post-deploy WIM build`. These describe recovery images, which can have different builds from Windows itself. The source build helps detect a Windows 10/11 image mismatch. Compare the image and registration before drawing conclusions from a version difference.

Depending on the stages reached, a full update can also log the following details.

- **The registered-source fingerprint captured before source acquisition**: `Captured registered-source fingerprint: location=..., version=..., hash=...`. This is the value the pre-`/disable` race detector compares against later.
- **The base WIM source-selection decision**: `Base WIM source selection: <reason> -> <path>`. The reason names the branch — `no hash-validated LKG present; using registered`, `registered at least as new as LKG`, `registered older than LKG`, `metadata comparison indeterminate; using hash-validated LKG`, `registered not usable; using hash-validated LKG`, or `neither registered nor hash-validated LKG usable; GitHub cold-start`.
- **The strip stage's inventory and progress**: `Strip: pre-strip third-party inventory: N package(s)`, followed by one line per package (`Strip:   <OEM#.inf> | <provider> | <version> | <original filename>`), then `Strip: removed <OEM#.inf>` per removal and a terminator (`Strip: verified zero third-party drivers remaining after removing N package(s)` or `Strip: image already has zero third-party drivers`).
- **The classifier's per-driver diagnostic loop (v50 patch 2)**: `Source-ownership decision: pre-strip third-party inventory: N package(s)`, followed by one line per entry (`  <Driver> | <ProviderName> | <Version> | <OriginalFileName>`). This runs in Step 3 before the source-ownership classification returns, so it fires on every source that has any pre-strip driver entry regardless of which ownership class the classifier reaches. On a `Foreign-No-Drivers` source (zero pre-strip drivers) no per-entry lines are printed. The loop is the operator's view of *which* driver triggered a `Foreign-With-Drivers` classification; the classification line alone names the count.
- **The pre-injection third-party driver count**: `Pre-injection third-party driver count: N`. Under v47 this should be 0 unless the filterless and filtered DISM queries disagree (see the note in the Reporting a bug section below).
- **Source checks** such as `Registered-source recheck at pending deployment switch : unchanged`. The stage name identifies where the check ran. [Changed sources](#the-pre-disable-race-detector-fired-v47-patch-1) require review before proceeding.
- **The registered-versus-deployed metadata comparison** at the drift detector: `Registered WinRE metadata: <ver>|<sp>; last deployed: <ver>|<sp>` (or `(none)` on the first v47 run).
- **The deployed metadata anchor written at state-write time**: `Deployed WinRE metadata: <ver>|<sp>`.

Live actions try to open `C:\ProgramData\OEM\Logs\WinREManager.lock` exclusively. `Another WinRE Manager instance is already running` means opening the lock raised an I/O error. Check for an active run first. `Could not set up program lock` indicates another setup failure. Repair and Restore require the handle, while Backup can continue after some setup errors. `-DryRun` skips the lock. See [concurrent instances](#the-script-exited-with-a-rename-error-concurrent-instance).

Several additional lines are logged on the full-update path; the elevation guard adds one on its refusal path. The **elevation guard** (v48 patch 2) either logs `FATAL: WinRE Manager requires an elevated (Administrator) PowerShell session.` and exits before the program lock and before hardware probes, or passes silently. On refusal it creates the log directory itself so its FATAL message has somewhere to be written. The **architecture gate** logs either `Unsupported OS architecture '<arch>': this manager supports x64 only.` and exits `EXIT_WARNING`, or `Architecture gate passed: x64` and continues. The **`LocalInputsId`** is logged as `LocalInputsId: <hash>` immediately after the architecture gate. On the intervening-anchor path, the **anchor plan** is logged as `Intervening-anchor plan: anchor is disk <n> part <m>; anchor shrink <N> MiB -> planned anchor size <M> MiB; recovery partition will be created at offset <O> MiB`. The **transactional WIM replacement** logs `Preserving existing target ... as rollback copy at <path>` when the target had a pre-existing WIM, and either `Rollback copy restored to <path>` or `rollback restore hash verification failed` depending on the outcome. See the corresponding sections below.

The pre-deployment gates, the post-run persistence features, and the backup and restore actions produce their own log lines. The features with their own sections are:

- **The source-ownership classification gate** — classifies each candidate source WIM into one of four ownership classes and may preserve a `Foreign-With-Drivers` source as-is rather than strip-and-reinject.
- **The never-downgrade storage-driver check** — refuses to inject a storage driver that would be a version downgrade against one already present in the mounted image.
- **The pre-deployment storage-applicability gate** — the last refusal before the WIM is written to the active route: every present SCSIAdapter-class device on the machine must have at least one INF in the candidate whose `HardwareID` or `CompatibleID` prefix-matches one of the device's IDs.
- **The native-boot VHDX fail-closed gate** — refuses destructive operations on a machine whose OS volume is on a native-boot VHDX.
- **The backup action** (`-Action Backup -BackupPath <dir>`) — captures a byte-for-byte copy of the currently registered WinRE WIM plus a `backup.json` sidecar.
- **The restore action** (`-Action Restore -BackupPath <dir>`) — writes a previously captured WIM back to the active route.
- **The temporary crash-recovery scheduled task** (`WinRE Manager - Resume`) — registered by every Repair or Restore run, deleted on clean completion, preserved on interruption.
- **The stable install location** for the permanent maintenance task (`C:\ProgramData\OEM\WinRE-Manager\WinRE.ps1`) — the wrapper's install option copies the script there, hash-verifies, and registers the task against the copy.

The v50 patch 3 release replaces the v50 patch 1 resume-task protected-path guard with a staging design, and extends the manager config trust gate. Two sections below cover the new forms:

- **The resume-script staging design** — the SYSTEM resume task executes a staged copy of the running script placed at `C:\Recovery\OEM\Resume\WinRE.ps1` under an explicit DACL, rather than the script's original path. Staging failure at any step (staging-directory creation, stale-directory clear, script copy, hash verification, or the final trust check) skips the resume task with a warning. The v50 patch 1 guard and the v50 patch 3 first-revision three-path check both shipped a false positive on every development checkout, which the staging design closes.
- **The extended manager config trust gate** — trusts `C:\ProgramData\OEM\WinRE-Manager\manager.json` only when the ACL owner is SYSTEM or Administrators, no Allow ACE grants a modify-capable right to a principal outside SYSTEM, Administrators, or TrustedInstaller, and the config file itself passes the check in addition to its containing directory and that directory's parent. An untrusted config is treated as absent.

The v50 patch 2 release adds one more suppression boundary with its own section below:

- **The non-OS sweep suppression boundary** — `Remove-StrayRecoveryPartitions` suppresses the entire non-OS-disk sweep when the running OS is detected inside a known hypervisor (via `Test-RunningInVirtualMachine`), and preserves any non-OS disk whose `BusType` is `File Backed Virtual` individually regardless of the hypervisor detection result. Neither suppression changes the run's exit code. See "The non-OS sweep was suppressed (v50 patch 2)" below.

The v50 patch 4 release introduced the historical **Step 5 fail-closed guard**, **resume-script staging warn or refusal**, and **resume-task staging lifecycle flags** documented below. Patch 5 moved indeterminate-status checks into `Main` and pending deployment; the Step 5 section retains its historical heading but documents current messages and outcomes. Staging still refuses unsafe contents, warns about an untrusted parent chain, and fails before destructive repair when an unsafe staging path and an unverified leftover SYSTEM task cannot be reconciled.

One startup guard then runs before any state-modifying action: the Audit Mode guard. It logs a distinct deferral message when it fires. Under the v43 patch 5 (further revision 5) policy, BitLocker state is not consulted at startup — the target volume is not known until the classifier has resolved the reagentc-registered location, and the BitLocker decision is made where the action is taken. Two places consult BitLocker state as part of a decision: the enable-only path and the full-update deploy step prepare the **target recovery partition** through `Set-RecoveryPartitionReadyForWinRE`; and the OS-fallback route checks C: through the OS-fallback gate. Each logs a distinct message; see the corresponding sections below. The destructive path reads C:'s BitLocker state only for diagnostic logging and does not gate on it — only the OS-fallback route does, because on that route the target volume *is* C:.

One further check that runs early and can defer the run is the VMD hardware presence detection. It is fail-closed: a PnP enumeration error is treated as indeterminate rather than as VMD hardware absent. See "VMD hardware detection was indeterminate" below.

One classifier message that fires early, without stopping the run, is the label-only classifier WARN (v44 patch 7). When the active WinRE location resolves to a partition whose GPT type is not the recovery GUID and whose MBR type is not `0x27`, but whose volume label is `Recovery` or `WINRE`, the classifier logs a WARN and does **not** treat the partition as a recovery partition. See "The machine keeps rebuilding and never takes the fast path (label-only recovery partition)" below.

One further class of deferrals was introduced in v45 patch 1: the pre-shrink deferrals from `Ensure-AdequateRecoveryPartition`. The function returns a `Deferred` result with a specific `Reason`, and when `RetrySuppressible = $true` the main flow writes the deferral sidecar at `C:\Recovery\OEM\winre_partition_deferred.json`. v46 patch 2 and v47 patch 1 added further reasons to this set. See "The destructive replacement was deferred before partition deletion" below for the full list of reasons and their resolutions.


## The machine has no recovery partition and WinRE is disabled

**Check the current installation.** From an administrator terminal in the running Windows installation, use [`reagentc /info`](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/reagentc-command-line-options?view=windows-11#info) to see the Windows RE status and location. In the test harness, choose **1** to see the recovery partitions and their disks. An empty location while WinRE is disabled can occur even if the image still exists.

- **A repair was interrupted or the log shows a partition was deleted.** WinRE may be unavailable until recovery succeeds. Preserve the logs, pending record and candidate. Follow [pending deployment recovery](#a-pending-deployment-needs-review-v50-patch-5) before changing any registration or partitions. A restored Windows partition size does not bring back a deleted recovery partition.
- **No pending work and a recovery partition exists.** If WinRE is disabled, the manager can sometimes re-enable the existing image. If Windows reports an enabled but unreadable location, follow [location checks](#the-active-winre-route-could-not-be-resolved-to-a-partition-v46-patch-2).
- **No pending work and no recovery partition.** Review the preview, disk layout and backups before [running Repair](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/README.md#just-want-to-fix-winre-on-your-pc). The manager can create a dedicated partition when the layout and available space permit it. **Restore** cannot recreate a partition. If Windows cannot start normally, use [Windows recovery media](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/windows-recovery-environment--windows-re--technical-reference?view=windows-11#entry-points-into-winre) or get help from your administrator.

After repair, check the result and run `reagentc /info` again. A successful registration is different from a successful recovery boot.

**Reading older logs.** On 2026-09-28 a Dell Latitude 3550 and HP ProBook 450 G10 running Windows 11 build 26200 lost recovery access during Device Encryption. `Protection Off` did not mean the disk was fully decrypted. The old message `Recovery partition is STILL BitLocker-encrypted after recreate` identifies the earlier delete-and-recreate retry. That retry was removed in v43 patch 5. Use the current release and check the [actual target volume](#the-os-fallback-route-deferred-because-c-is-encrypted). Do not turn off encryption on C: to force a repair.

## The script refused to run because it is not elevated (v48 patch 2)

**Symptom.** The script exits with code 3 (`EXIT_FATAL`) in milliseconds. The FATAL message is written to `C:\ProgramData\OEM\Logs\WinRE-Manager.log`; the guard creates the log directory first so the message has somewhere to be written, even on a machine that has never run `WinRE.ps1` before.

**Log signature.** On the console (and in the log if `C:\ProgramData\OEM\Logs\` already existed):

```
[ERROR] FATAL: WinRE Manager requires an elevated (Administrator) PowerShell session. Re-run from an elevated prompt, or launch via the scheduled task's SYSTEM context. No changes have been made to WinRE, partitions, BitLocker, drive letters, the workspace, or the state file.
```

**Cause.** The v48 patch 2 elevation guard runs inside the outer `try` block, immediately after `Initialize-RunSummary` and before the program lock, before hardware probes, before the manifest fetch, and before any state-modifying action. On refusal it creates the log directory itself so its FATAL message has somewhere to be written. It checks whether the current process has the Administrator role; if not, it refuses in milliseconds rather than proceeding through several minutes of setup work before failing at `Mount-WindowsImage` with an ambiguous FATAL.

**This is expected behavior, not a bug.** The guard exists precisely to convert an expensive, ambiguous failure into a fast, clear one. Do not file a bug for this signature.

**Resolution.** Relaunch from an elevated prompt or via `scripts\WinRE-Manager.cmd`. From a normal PowerShell:

```powershell
Start-Process powershell -Verb RunAs
```

Then run `.\scripts\WinRE.ps1 -DryRun` or `.\scripts\WinRE.ps1` from the elevated window. The guard also accepts the `NT AUTHORITY\SYSTEM` context used by the scheduled task, so a scheduled run under SYSTEM is not affected.

**Under `-DryRun` the guard still fires.** DryRun avoids destructive operations, but it still reads partition tables, calls `reagentc /info`, and reads DISM metadata; refusing unelevated DryRun keeps the behavior unambiguous.

## The script refused to run because the OS architecture is not x64 (v48 patch 1)

**Symptom.** The script exits with code 2 (`EXIT_WARNING`) before the manifest fetch. The machine is unchanged: no partition touched, no WIM deployed, WinRE not disabled, no state file written.

**Log signature.**

```
[WARN] Unsupported OS architecture '<arch>': this manager supports x64 only. No WinRE, partition, image, checkpoint, or recovery-state changes have been made. The machine remains as it was before this run; the previous WinRE route (if any) is untouched. ARM64 support would require a separate, tested change to the WinRE image pipeline.
```

Where `<arch>` is one of `ARM64`, `x86`, or `unknown`.

**Cause.** The v48 patch 1 architecture gate refuses to run on any architecture other than `x64`. The pipeline has not been validated on ARM64 or x86, and the architecture token is not a `DesiredStateId` component, so nothing upstream would have flagged a mismatch if the pipeline had proceeded. The gate makes the refusal explicit and named rather than letting the machine reach a pipeline stage it was not built for.

**This is a stable deferral, not a transient failure.** Any machine whose architecture is not `x64` will continue to exit 2 on every run until the manager adds support or the machine is replaced. Do not retry expecting a different result.

**Diagnostic steps.** To confirm what the guard saw:

```powershell
[Environment]::Is64BitOperatingSystem
$env:PROCESSOR_ARCHITECTURE
$env:PROCESSOR_ARCHITEW6432
Get-CimInstance Win32_OperatingSystem | Select-Object OSArchitecture, Caption, BuildNumber
```

The guard uses `PROCESSOR_ARCHITECTURE` with `PROCESSOR_ARCHITEW6432` taking precedence when present; `Win32_OperatingSystem.OSArchitecture` is consulted only as a 32-bit-OS fallback when the process architecture is unrecognized. On x64 hardware running an x64 OS, `PROCESSOR_ARCHITECTURE` reads `AMD64` and the guard passes with `Architecture gate passed: x64`. On ARM64, it reads `ARM64` and the guard refuses. If the tokens look wrong for your hardware, file a bug with all four of the values above.

**Under `-DryRun` the gate still fires** and exits `EXIT_WARNING` unconditionally, because the architecture is a property of the machine and not of the run mode.

## The script refused to run because the OS volume is on a native-boot VHDX (v49)

**Symptom.** The script exits with code 2 (`EXIT_WARNING`) before the destructive sequence begins. The machine is unchanged: no partition touched, no WIM deployed, WinRE not disabled, no state file written.

**Log signature.** The refusal line begins with `Native-boot VHDX gate refused:`. The most common form is:

```
[WARN] Native-boot VHDX gate refused: OS disk (disk <n>) is 'File Backed Virtual' and at least one other disk is on a physical bus (<bus types>). This is the native-boot VHD/VHDX topology: the running OS disk is a VHD/VHDX stored on a host physical disk, and the host disk appears to the running OS as a non-OS disk. The existing recovery-partition classification would treat the host disk's recovery partition as a stray candidate. Every destructive partition operation is refused.
```

Additional variants of the same prefix fire when the OS partition, OS disk, or OS disk BusType cannot be resolved, or when another disk's BusType is unreadable. The refusal always precedes any partition or WinRE change; the state file is unchanged.

**Cause.** The v49 native-boot VHDX fail-closed gate refuses to run destructive operations when the OS volume is on a native-boot VHDX. The gate identifies a `File Backed Virtual` OS disk with other visible nonvirtual disks. Ordinary Hyper-V or VirtualBox guests are not refused merely because their disks are stored in virtual-disk files; native-boot support remains a separate policy decision. The refusal is protective.

**If the topology is unchanged**, the same native-boot configuration will be refused again. An inventory error may be transient. Check the complete disk inventory before diagnosing native boot.

**Diagnostic steps.** To see what the guard saw:

```powershell
Get-Partition -DriveLetter C | Format-List DiskNumber, PartitionNumber
Get-Disk | Format-Table Number, FriendlyName, BusType, OperationalStatus
```

The filename alone does not determine the outcome. If the inventory is incomplete, resolve the storage errors first. On a confirmed native-boot configuration, leave the refusal in place. Do not detach the backing disk to get past the check.

## The machine is in Audit Mode / OOBE / sysprep

**Symptom.** Live Repair or Restore defers during Windows setup with code 2 before changing WinRE or partitions. Backup has a separate path.

**Log signature.** Look near the start of the run, after the program lock check.

```
[WARN] Deferring WinRE Manager: Windows is not in a normal-running state (Setup\State\ImageState=<value>). reagentc /enable is blocked with 0x4c7 during Audit Mode, OOBE, and the sysprep generalize/specialize phases regardless of WIM correctness. No WinRE or partition changes will be made.
[WARN] Complete OOBE, sign in to a normal desktop session, and re-run this script.
```

Under `-DryRun` the first line reads `Would defer` instead of `Deferring`, and the run continues.

**Cause.** The manager waits for normal Windows startup because it has encountered `ERROR_CANCELLED` (`0x4c7`, 1223) during setup. Microsoft documents [special handling for Audit Mode](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/reagentc-command-line-options?view=windows-11#enable). WinRE Manager does not use the Audit Mode override.

The guard reads `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Setup\State` → `ImageState`. A nonempty value other than `IMAGE_STATE_COMPLETE` defers live Repair and Restore. An absent or unreadable value does not trigger this check.

Field case: **Dell Latitude 5530** (12th Gen Intel i7-1265U, Windows 11 build 26200). The machine was in Audit Mode when the script first ran. The previous code (which had no Audit Mode guard) deployed the WIM successfully through Step 5 and then failed at `reagentc /enable` with `0x4c7` on two consecutive runs. It also wrote a state file recording the deployment as complete, so every subsequent run took the enable-only path and failed the same way — a permanent loop. After the user completed OOBE, signed in, and ran `reagentc /enable` manually, it succeeded on the first attempt with the same WIM. That confirms Audit Mode was the only blocker. This is the case that motivated the Audit Mode guard.

**Resolution.**

1. Complete OOBE on the machine. Sign in to a normal desktop session.
2. Confirm the state has resolved:

   ```powershell
   (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Setup\State" -Name ImageState -ErrorAction SilentlyContinue).ImageState
   ```

   A completed setup normally reports `IMAGE_STATE_COMPLETE`. If a different value persists on a normal desktop, record it and [report the problem](#reporting-a-bug). Do not change the setup registry value to bypass the check.
3. Run the manager again after setup completes.

## VMD hardware detection was indeterminate (v44 patch 6)

**Symptom.** The run exits with code 2 (`EXIT_WARNING`) and the machine is untouched: no partition work, no WIM deployment, no `reagentc` calls, and the state file is unchanged (or absent). The run got as far as the VMD hardware presence check and could not complete it.

**Log signature.** The last lines of the run before exit:

```
[WARN] VMD hardware detection reported N error(s) during PnP enumeration: <error> - treating VMD presence as indeterminate.
[WARN] VMD hardware detection was indeterminate; deferring because the driver set cannot be safely determined. Re-run when PnP enumeration is healthy.
```

Followed by `Released program lock` and exit code 2.

**Cause.** As of v44 patch 6, the VMD hardware presence check is fail-closed. It enumerates present PnP devices matching the manifest's VMD device IDs; if the enumeration itself reports an error, the script treats VMD presence as **indeterminate** rather than as "VMD hardware absent". This is deliberate: on a machine that genuinely has VMD hardware, guessing "absent" would select a driver set that omits the VMD package, and the deployed WinRE would not be able to see the OS disk.

Common causes of the enumeration error:

- The Plug and Play service or the Windows Device Management service is in a bad state.
- An antivirus or EDR product is blocking device enumeration (some products do this under specific policy configurations).
- A pending driver installation or a device in an error state is preventing the PnP manager from completing the query.
- A Windows component store issue affecting the `Get-PnpDevice` cmdlet.

**Why the run stops.** The VMD driver set is a function of VMD hardware presence. If VMD presence cannot be determined, the correct driver set cannot be selected. Proceeding on a guess would risk deploying a WinRE that cannot see the OS disk on a VMD-based machine — the exact failure mode that the v44 patch 1 `DesiredStateId` change was designed to prevent, and one that is worse than deferring. The deferral is a protective stop, not a degraded-success.

**Resolution.**

1. **Confirm the PnP services are healthy.**

   ```powershell
   Get-Service -Name "PlugPlay", "DeviceAssociationService", "DeviceInstall" | Select-Object Name, Status, StartType
   ```

   All three should be `Running`. If any is stopped, start it:

   ```powershell
   Start-Service -Name <name>
   ```

2. **Check for a pending driver installation or a device in an error state.** Open Device Manager and look for any device with a yellow warning icon. A device with a failed driver load can prevent `Get-PnpDevice -PresentOnly` from returning a clean result.

3. **If an antivirus or EDR product is in use, check whether it has a policy blocking device enumeration.** Some products have a documented setting for this. Consult the vendor's documentation.

4. **Re-run the harness Option 1 diagnostic.** It exercises the same `Get-PnpDevice` query and reports either the matching device count or the same enumeration error production saw. If the harness succeeds where production failed, the error was transient.

5. **Re-run `WinRE.ps1`.** Once the PnP enumeration is healthy, the run proceeds normally.

**Do not disable the fail-closed check.** The check exists because guessing wrong on VMD presence produces a recovery image that cannot see the OS disk. The cost of a deferral is one pipeline run; the cost of bypassing the check is a machine with a non-functional recovery environment. If the check is firing repeatedly, the underlying PnP service issue is the problem to solve.

## The log shows `CmdletizationQuery_NotFound_DiskNumber` (v46 patch 2)

**Symptom.** The production log or the harness Option 1 diagnostic shows one or more lines reading:

```
Get-Partition : No MSFT_Partition objects found with property 'DiskNumber' equal to 'N'.  Verify the value of the property and retry.
At C:\Users\...\Downloads\Test-WinRE.ps1:NNN char:NN
+                      Get-Partition -DiskNumber $diskNum | Where-Objec ...
+                      ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
```

The error is non-terminating, so the run continues and completes normally; the summary and every subsequent section of the diagnostic are unaffected.

**Cause.** A disk that exposes no MSFT_Partition objects — typically an empty SD/MMC card reader, an empty USB enclosure, or a disk with no recognized partition table — causes `Get-Partition -DiskNumber N` to throw `CmdletizationQuery_NotFound_DiskNumber`. The disk is reported by `Get-Disk` (so it enters the loop in `Get-RecoveryPartitions`), but it has no partitions (so the `Get-Partition -DiskNumber` call finds nothing and throws). The error surfaces on every `Get-RecoveryPartitions` invocation — three times in the reference diagnostic.

Field case: **HP EliteBook 8 G1i 16 inch Notebook AI PC** with an SD/MMC card reader (disk 1, no partitions), 2026-10-02 15:20. The error appeared three times in the pre-fix harness diagnostic on that machine.

**Resolution.** Upgrade to v46 patch 2 (production) or harness v22 or later. Both add `-ErrorAction SilentlyContinue` to the two `Get-Partition -DiskNumber $diskNum` calls inside `Get-RecoveryPartitions`. The behaviour on disks that do expose partitions is unchanged; the guard only silences the throw on disks that expose none.

**Is this a problem on a pre-v46-patch-2 build?** No. The error is cosmetic — the diagnostic continues after each occurrence, the machine state is not affected, and no decision the script makes depends on the missing partitions. The correct response, if you see it, is to note the disk number the error names (it is a disk with no partitions) and confirm the rest of the diagnostic is complete.

## The strip stage failed (v47 patch 1)

**Symptom.** The run exits with code 2 (`EXIT_WARNING`) and the machine is untouched: no WIM was deployed, no partition was deleted, WinRE was not disabled, and no `reagentc` call was made. The state file is unchanged (or absent). The run got as far as mounting the base WIM, and the strip stage could not prove the mounted image was free of third-party drivers.

**Log signature.** One of the following before the abort line:

```
[ERROR] Strip: initial Get-WindowsDriver enumeration failed: <error> - candidate rejected
```

or

```
[ERROR] Strip: re-enumeration failed at iteration <n> : <error> - candidate rejected
```

or

```
[ERROR] Strip: enumeration entry has no Driver field (published INF name) - candidate rejected
```

or

```
[ERROR] Strip: Remove-WindowsDriver failed for <OEM#.inf> : <error> - candidate rejected
```

or

```
[ERROR] Strip: exhausted iteration budget (<n>) without reaching zero - candidate rejected
```

Followed by:

```
[ERROR] Strip stage failed - candidate rejected. Dismounting with -Discard and deferring before injection, export, partition work, or WinRE disable.
```

Followed by the dismount, checkpoint rollback to Step 2, and removal of `base.wim` and any stale `winre_optimized.wim`, then exit code 2.

**Cause.** The v47 strip stage is a hard gate. It uses `Get-WindowsDriver -Path $MountDir` **without `-All` and without a provider filter** to enumerate the third-party inventory of the mounted image, removes each published `OEM#.inf` one at a time, and re-enumerates after each removal. It succeeds only when a fresh enumeration returns zero entries. Every failure mode is treated as a candidate rejection:

- **Initial enumeration failed.** `Get-WindowsDriver` itself threw on the mounted image. Common causes: the image is corrupt or partially written, DISM cannot read the image's driver store, or a DISM servicing stack issue is preventing the query.
- **Re-enumeration failed at iteration N.** The initial enumeration succeeded but a subsequent one threw. This is unusual and often indicates a DISM state that degraded during the removals.
- **Enumeration entry has no `Driver` field.** A returned driver entry is missing the published INF name the removal call needs. This is a DISM return-shape anomaly.
- **`Remove-WindowsDriver` failed.** The removal call for a specific published INF returned an error. Common causes: the driver package is marked non-removable in the image, the image is locked, or a DISM servicing stack error.
- **Iteration budget exhausted.** The loop ran more iterations than the budget allowed without reaching zero. This usually means removals are succeeding but new third-party entries keep appearing — an unusual state that the hard gate refuses to interpret.

**Why the run stops.** Microsoft documents `Get-WindowsDriver` / `Remove-WindowsDriver` and offline WinRE servicing with DISM, but the "strip-everything-then-inject-the-recipe" pattern is the project's own engineering choice. Its safety property is that the deployed image is a deterministic function of Microsoft's WinRE base plus the current recipe — with no memory of prior rebuilds. That property only holds if the strip is provably complete. If the strip cannot prove zero third-party drivers remain, the candidate WIM's provenance is not deterministic, and deploying it would reintroduce the driver-accumulation problem the v47 design exists to eliminate. The abort is a protective failure, not a degraded-success: the run stops before anything is committed.

**Enumeration failure is never interpreted as zero.** A DISM query that throws is not evidence that the image has zero third-party drivers — it is evidence that the query could not be answered. The gate is deliberately fail-closed on this point.

**Resolution.**

1. **Re-run the harness Option 1 diagnostic** to confirm the underlying Windows tooling is healthy. In particular, confirm the DISM cmdlet check (Check 11) passes — `Mount-WindowsImage`, `Dismount-WindowsImage`, `Get-WindowsImage`, `Add-WindowsDriver`, and `Get-WindowsDriver` must all be present.

2. **Check the log line above the failure** for the specific error. The candidate rejection reason names the exact failure: an enumeration error, a removal error, a missing `Driver` field, or a budget exhaustion.

3. **If the failure is on the initial enumeration**, the mounted image may be corrupt or partially written. Check the workspace's `base.wim` size against the source from which it was copied; a partially-written base image can cause a DISM read failure. The next run re-acquires the base WIM from source and retries.

4. **If the failure is `Remove-WindowsDriver failed` for a specific INF**, the driver package may be marked non-removable in the image. This is uncommon for the OEM WinPE driver packs that the recipe typically adds, and it usually indicates an image whose driver store has been modified outside the project's own pipeline. On a machine whose registered WinRE is the source, this may be a Windows Update-delivered image with a package the removal API cannot touch. Investigate the driver store state on the mounted image if you have a way to reproduce the mount outside the script.

5. **If the failure is `exhausted iteration budget`**, the removals are not converging. This is unusual and warrants a bug report; include the full log (the per-iteration removal lines are logged).

6. **After identifying the cause, resolve it and re-run `WinRE.ps1`.** The checkpoint is at Step 2 and the workspace was cleaned by the gate; the next run re-acquires the base WIM and re-runs the strip.

**Not to be confused with the OEM or VMD injection failure.** Both are protective stops in Step 3, but they fire at different points: the strip failure fires between mount and injection; the injection failure fires after the strip succeeded, during the recipe-injection step. The log signatures are distinct — the strip failure's abort line reads `Strip stage failed - candidate rejected`; the injection failure's abort line reads `Image injection did not complete. Stopping before Step 4 and before any deployment.`

**Field status.** The strip stage with a non-zero third-party driver set has not been exercised in a v47 production run. The ASUS PRIME H510M-D v47 field run took the strip as a no-op (the registered image was already clean). If you see this section's log signature on a machine — especially the initial-enumeration or removal-failure variants — please capture the full log and file a bug per the [Reporting a bug](#reporting-a-bug) section.

## The source-ownership classification preserved a foreign WIM (v49)

**Symptom.** The log classifies the source as `Foreign-With-Drivers`: the WIM contains third-party drivers and has no positive manager-ownership evidence. This means its bytes are preserved. It does not establish that WinRE is enabled or that its partition has enough servicing space.

**What patch 5 does.** The servicing candidate is dismounted with `-Discard`; there is no strip, injection, ResetBase, provenance write or export of the preserved image. The recovery layout is assessed independently. An adequate dedicated route avoids unnecessary partition work. An OS-hosted image or undersized dedicated partition can enter unchanged-image relocation using the independently verified source. Before preserved-image relocation, a read-only mount checks storage-driver applicability and is discarded.

The HP 14s-dq2xxx v50.4 logs illustrate the distinction: its foreign image was preserved, but its recovery partition had only about 114.6 MiB free and failed the 250 MiB reuse requirement. The 1300 MiB creation bucket is a separate calculation; neither ample C: free space nor `Enabled` proves that the subsequent shrink or recovery boot will succeed.

**Resolution.** Read the final layout, registration, hash-verification and pending-operation outcome. `PRESERVED-DEDICATED` means the preserved image is on a suitable dedicated layout with the required checks completed; a warning or pending operation needs the condition named in the log resolved. Do not infer functionality solely from the preservation message. `ForeignSourceAcceptedHash` records accepted bytes separately from `CurrentImageHash`; relocating the WIM grants no ownership.

Deleting the state file does not turn a foreign image into a manager-owned one. If servicing it with the manager's recipe is the intended administrative change, provide an appropriate positively owned or in-box source and review the resulting plan. Preserve any unresolved pending-operation record and candidate first.

## The never-downgrade storage-driver check discarded the candidate (v49)

**Symptom.** The log names an INF basename and source/candidate versions where the prepared candidate would replace a storage driver with an older version. The entire servicing candidate is discarded rather than retaining a partly normalized image.

**Cause.** After injection, the check compares storage-class drivers with the pre-strip inventory by INF basename. On a downgrade, the candidate is dismounted with `-Discard` and the original source bytes are preserved. Patch 5 evaluates the source's recovery layout independently and can relocate that unchanged source. Preservation therefore does not imply that no partition work occurred, nor that the source was already enabled or bootable.

**Resolution.** Inspect the final route and any pending-deployment outcome. If the driver version comparison is unexpected, report the INF basename, both version strings and the vendor's versioning evidence. To produce a serviced replacement, correct the stale manifest/OEM package before re-running. Do not erase an unresolved pending record merely to force the new recipe: that operation still owns its recovery candidate.

## The pre-deployment storage-applicability gate refused the candidate (v49)

**Symptom.** The run exits with code 2 (`EXIT_WARNING`) immediately before the deploy step. The machine is unchanged: no WIM was written to the active route, no partition was touched, WinRE was not disabled. The candidate WIM was fully prepared — mounted, strip-applied or preserved per source-ownership, injected per the manifest and OEM resolution — and then refused by the last check before deployment.

**Log signature.** The gate logs an input summary and a verdict. On a pass:

```
[INFO] Storage applicability: parsed <n> INF(s) and collected <m> unique hardware ID(s); machine has <k> SCSIAdapter-class device(s)
[INFO] Storage applicability: controller '<controller-name>' has a matching INF in the candidate image
[INFO] Storage applicability: Applicable=True, Controllers=<k>, Matched=<k>, Reason=all <k> storage controller(s) have at least one matching INF
```

On a refusal, the per-controller line names the unmatched device and its hardware IDs, and the verdict line is an ERROR:

```
[WARN] Storage applicability: controller '<controller-name>' (InstanceId <instance-id>) has NO matching INF in the candidate image - hardware IDs considered: <ids>
[ERROR] Storage applicability gate rejected the candidate: <n> of <k> storage controller(s) have no matching INF in the candidate image. Dismounting with -Discard and deferring.
```

**This gate has never fired in the field.** A field log of the refusal is high-signal.

**Cause.** The v49 pre-deployment storage-driver applicability gate is the last refusal before the WIM is written to the active route. It verifies that every present SCSIAdapter-class device on the machine has at least one INF in the candidate whose `HardwareID` or `CompatibleID` prefix-matches one of the device's IDs. A candidate that leaves any controller unmatched is refused. The gate was added after the ASUS incident: a machine whose controller (`PCI\VEN_8086&DEV_7D0B`) was not in the manifest's VMD patterns would have received a candidate with no driver for it — a recovery environment that boots but cannot see the OS disk.

**This is a protective refusal.** Proceeding would deploy a candidate that does not match the machine's hardware. The refusal defers the machine with `EXIT_WARNING` until the manifest, the OEM pack resolution, or the machine's controller set is updated.

**Resolution.**

1. **Confirm the machine's controllers.** Run `scripts\Test-WinRE.ps1` Option 1. The "Storage controllers" block lists every SCSIAdapter-class device with its friendly name, InstanceId, and the union of `HardwareID`, `CompatibleID`, and the InstanceId prefix.
2. **Compare the machine's controller IDs against the manifest's VMD patterns.** The harness Option 1 diagnostic shows both side by side. If the machine's controller is a VMD device that the manifest does not list, the manifest is stale.
3. **Compare against the injected candidate.** If the candidate was sourced from an OEM pack whose INFs do not cover the machine's controller, the OEM pack may be a stale version. Verify by re-running harness Option 6, 7, or 8 (per vendor) against live sources.
4. **Fix the underlying data.** Update the manifest's VMD `requiredDevices` patterns to include the machine's controller, or update the OEM pack resolution to a version whose INFs match. Then delete the state file and re-run.
5. **File a bug.** The applicability gate has never fired in the field. A field log of the gate firing is high-signal for the project. Include the harness Option 1 "Storage controllers" block, the manifest version, and the candidate's injection source.

## The pre-`/disable` race detector fired (v47 patch 1)

**Symptom.** The log shows `Registered-source recheck at <stage> : CHANGED` or explains that the registered image could no longer be verified. A Windows update, another servicing tool or a registration change may have intervened while the manager was preparing its image.

Compare `Captured registered-source fingerprint` with the recheck. When available, `location`, `version` and `hash` identify what changed. The check detects drift but cannot lock out Windows servicing.

- A refusal before deployment staging can return warning **2**. If staging already copied the image, the independent copy may remain for inspection.
- A change detected during a pending operation can occur after partition work. Read the summary and `Pending deployment stopped` error, if present. A different readable image discovered during failure handling can result in **3**. Do not assume the old partition survived or the checkpoint was reset.

**What to do.** Let Windows Update or any other active servicing finish. Check `reagentc /info` and the detailed log. Review [pending deployment recovery](#a-pending-deployment-needs-review-v50-patch-5) before retrying. If the change is unexplained, keep the fingerprint and recheck lines for a [bug report](#reporting-a-bug).

## The rebuild ran because the registered WinRE metadata changed (v47 patch 1)

**Symptom.** The run takes the full-update path on a machine that would otherwise have taken the fast path. The state file's `DesiredStateId` matches the current one, but the rebuild runs anyway. This is the v47 drift detector's behavior, and it is a correct response to any of several conditions.

**Log signatures.** Any of the following appears before the full-update path begins:

```
[INFO] Registered WinRE metadata: <ver>|<sp>; last deployed: <ver>|<sp>
```

followed by one of:

```
[INFO] State has no DeployedWinREMetadata anchor (previous deployment could not record it) - rebuilding
```

or

```
[INFO] Registered WinRE metadata changed from <old> to <new> - rebuilding
```

or

```
[INFO] Registered WinRE metadata could not be read - forcing rebuild so the repair path can replace the image
```

In the first two cases the rebuild is triggered by a metadata comparison; in the third, by an unreadable registered image.

**Cause.** The v47 patch 1 drift detector compares the currently-registered WinRE's DISM servicing metadata (`Version` + `SPBuild`) against the state file's `DeployedWinREMetadata` anchor. Three conditions force a rebuild:

1. **The state file has no anchor.** This is the case for every v46-or-earlier state file. The absence forces a rebuild on the first v47 run so that the anchor is written. After the first successful v47 run, the state file carries the anchor and subsequent runs evaluate against it. The rebuild is a one-time cost of the v46 → v47 migration.
2. **The anchor exists but does not match the current registered metadata.** This is the drift case: Windows Update serviced the registered WinRE, changing its `Version` or `SPBuild`. The detector forces a rebuild to bring the deployed WIM back into agreement with the current registered image. This is the intended behavior — Microsoft documents that an LCU bumps `SPBuild` while the base `Version` may remain unchanged, so both are compared.
3. **The registered metadata is unreadable.** `Get-WimServicingMetadata` failed on the registered WIM. This is a defensive force-rebuild: a valid-looking state file could otherwise let the script take the fast path over an unreadable registered image, which the repair path would then be unable to replace. The rebuild runs so the repair path can replace the image.

**What this replaces.** The v46 WIM-hash-as-rebuild-trigger is retired. Under v46, the fast path compared the deployed WIM's hash at the registered location against the state file's `CurrentImageHash`. A WIM recompression by an external tool changed the hash without changing the semantic desired state, producing a spurious rebuild. The v47 metadata comparison is semantically tighter: it compares the properties that actually indicate a servicing change, not the bytes.

**The tradeoff.** Microsoft documents that a Dynamic Update may change the contents of a serviced WinRE image without changing either `Version` or `SPBuild`. A DU delivered in that manner will not trigger a rebuild on its own. The `WIM_READY` checkpoint layer catches it via source-content-hash binding — an in-flight rebuild is protected because its staged WIM is bound to the source bytes at preparation time — but a completed prior deployment with no in-flight checkpoint will not be flagged. This is the metadata-neutral DU residual; see [CHANGELOG.md](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/CHANGELOG.md) under the v47 patch 1 entry.

**Resolution.**

1. **If the log shows `State has no DeployedWinREMetadata anchor`,** nothing needs to be done. This is the expected first-v47-run behavior. The rebuild writes the anchor, and subsequent runs take the fast path unless the metadata changes.

2. **If the log shows `Registered WinRE metadata changed from <old> to <new>`,** the registered WinRE was serviced by Windows Update between the last v47 run and this one. The rebuild is the correct response; no operator action is needed. If the metadata comparison fires on every run — the rebuild happens, the anchor is updated, and the next run's comparison fires again with a new pair of values — investigate whether something on the machine is repeatedly re-servicing the registered WinRE. This is unusual and warrants a bug report.

3. **If the log shows `Registered WinRE metadata could not be read`,** the registered image is unreadable. The rebuild runs to replace it. If the same message fires on the next run, the registered image is persistently unreadable and the machine is not converging — investigate the registered recovery partition's storage state. `Test-WinRE.ps1` Option 1's Build numbers block reports what the harness can see of the registered image; a `(none present at C:\Recovery\WindowsRE\winre.wim)` there plus the production log's persistent unreadable message indicates a real storage problem.

**Field status.** The rebuild-because-of-a-changed-anchor branch and the rebuild-because-of-an-unreadable-registered-image branch have not been exercised in the field. The ASUS PRIME H510M-D v47 field run took the rebuild via the DSI-mismatch branch (state file was stale from v46, so the metadata comparison was subsumed by the DSI mismatch and did not fire). If you see either branch on a machine, please capture the full log and file a bug per the [Reporting a bug](#reporting-a-bug) section.

## The base-WIM copy-integrity check rejected the candidate (v47 patch 2)

**Symptom.** The run exits with code 2 (`EXIT_WARNING`) after Step 2, before mount. No WIM was mounted, no partition was touched, WinRE was not disabled. The state file is unchanged (or absent).

**Log signature.** One of:

```
[ERROR] Base WIM copy hash mismatch: source=<source-hash>, copied=<copied-hash> - rejecting candidate
```

or

```
[ERROR] Base WIM copy is unreadable after Copy-Item - rejecting candidate
```

Followed by removal of `base.wim`, a checkpoint reset to Step 2, and exit code 2.

**Cause.** The copy-integrity check added in v47 patch 2 verifies that the bytes copied to `WorkDir\base.wim` match the selected source's SHA256. A mismatch means the copy failed partway, or the source was replaced by the OS between the hash and the copy. The check exists because the Step 3 and Step 4 checkpoints bind to the source hash; without it, a checkpoint could record a hash that does not describe the bytes that actually entered servicing.

**Resolution.**

1. Re-run `WinRE.ps1`. The checkpoint is at Step 2 and `base.wim` was removed, so the next run re-acquires the source from the selection chain.
2. If the mismatch recurs, investigate the source. A registered-WIM source that changes during acquisition is the same class of race as the pre-`/disable` race detector catches later; see "The pre-`/disable` race detector fired" above.
3. If the source was the LKG, verify its SHA256 manually against `state.CurrentImageHash`.

**Field status.** This check has not been exercised in the field.

## The checkpoint validator invalidated a legacy or drifted checkpoint (v47 patch 2)

**Symptom.** A checkpoint file was present at the start of the run, but the run took the full-update path from Step 1 or Step 2 anyway. The state file is unchanged.

**Log signature.** One of:

```
[WARN] Checkpoint step N has no recorded source identity (legacy or GitHub-sourced checkpoint); invalidating to rebuild from a known source
```

```
[WARN] Checkpoint step N source identity <hash> does not match the currently-selected source <hash> (<reason>); invalidating to rebuild
```

```
[WARN] Checkpoint step N source identity <hash> cannot be re-validated against the current selection (no selected source, or GitHub cold-start has no on-disk hash); invalidating to rebuild
```

Followed by removal of the checkpoint file and a re-read returning Step 0.

**Cause.** The v47 patch 2 checkpoint validator calls `Select-BaseWinRESource` on the live inputs and requires the currently-selected source hash to equal the checkpoint's recorded source hash. Any of three conditions triggers invalidation: the checkpoint is a v47 patch 1 Step 3 checkpoint carrying no source hash; the checkpoint was prepared from a GitHub cold-start (no on-disk source to bind); or the source the current selection rules would choose now has a different hash than the checkpoint recorded.

**Resolution.** Automatic. The run restarts from Step 1 against the current source. No operator action is required unless the invalidation fires repeatedly, which indicates the source is changing during preparation; in that case see "The pre-`/disable` race detector fired" above.

**Field status.** This path has not been exercised in the field.

## The source-selection helper could not use a source (v47 patch 2)

**Symptom.** Two distinct diagnostics, both emitted by `Select-BaseWinRESource` during Step 2 or during the checkpoint validator. Neither is an abort on its own; the run continues with the next source in the preference order.

**Log signature A -- registered WIM present but unreadable:**

```
[WARN] Registered WinRE candidate is present at <path> but its servicing metadata could not be read; treating as not usable
```

**Log signature B -- WIM found at a location that is not the registered location:**

```
[WARN] A WIM was discovered at <path> but not at the registered location; not treating it as a registered source
```

**Cause.** Signature A: `Get-WimServicingMetadata` failed on the registered WIM even though `Test-Path` returned true. The registered image may be corrupt, partially written, or held open by another process. Signature B: a WIM was discovered by the loose fallback-discovery path at a location that is not the reagentc-registered one. Under v47 such a WIM is deliberately excluded from source selection.

**Resolution.**

1. Run `Test-WinRE.ps1` Option 1 and check the "Build numbers" block. If the Active WIM build reads `unknown (active WIM not locatable)`, the registered image is corrupt or unreadable.
2. If signature A recurs on a machine whose registered WIM is expected to be valid, investigate the registered recovery partition's storage state; the same investigation applies as for the `Registered WinRE metadata could not be read - forcing rebuild` production message.
3. If signature B appears, the source selection is working as designed; the loose WIM is not a source-selection candidate under v47. A machine that later needs a rebuild will source from the LKG or the GitHub cold-start.

**Field status.** Neither path has been exercised in the field.

## The OS-fallback missing-WIM guard forced a rebuild (v47 patch 2)

**Symptom.** The run takes the full-update path instead of the enable-only path (or instead of the fast path) on a machine whose WinRE is registered via OS-fallback. This is the guard firing correctly.

**Log signature.**

```
[WARN] WinRE is registered via OS-fallback (location: <location>) but its winre.wim could not be read at that location (status=<status>) - forcing rebuild
```

**Cause.** Under v47 patch 2, the OS-fallback missing-WIM guard no longer requires WinRE to be `Enabled`. When the active route resolves to the OS partition but no readable WIM exists at the registered location, the machine must rebuild. Without the guard, a machine with WinRE `Disabled` and a matching state file could take the full-update path with `$needInject = $false`, and `$imageToCheck` could fall back to a loose WIM at `C:\Windows\System32\Recovery\winre.wim`, bypassing the strip and injection pipeline entirely.

**Resolution.**

1. If the run subsequently completes successfully (`Operating mode: DEDICATED` or OS-FALLBACK, exit 0), nothing needs to be done. The guard fired, the rebuild ran, the machine is healthy.
2. If the run exits with code 2 because the rebuild deferred, follow the corresponding deferral section above.
3. If the registered WIM is consistently unreadable at the OS-fallback location, investigate `C:\Recovery\WindowsRE\winre.wim` directly: the file may be corrupt, ACL-denied, or missing. The harness Option 1 "Target recovery partition state" block reports what the harness can see.

**Field status.** This guard is a v47 patch 2 code-review hardening. It has not been exercised in the field.

## The destructive replacement was deferred before partition deletion (v45 patch 1; v46 patch 2 and v47 patch 1 added reasons)

**What happened.** The manager could not safely prepare a dedicated partition. Read the summary's `Decision` and `Why` and the first specific warning. `DEFERRED` usually means exit **2**. Failed geometry restoration or an unresolved loss of a previous route can make the outcome fatal. A deferral before deletion does not by itself trigger OS-fallback.

**Examples from the log.** The resize target may be C: or an eligible intervening data partition.

- **`Dedicated recovery partition plan rejected: <specific reason>`** — the read-only plan found an unsupported layout, capacity or partition issue. Read the nested reason and [partition planning rules](recovery-partition.md).
- **`Pre-shrink free-space check could not read the OS partition (C:) volume (Get-Volume -Partition returned nothing). Refusing to shrink without verifying the 3 GiB reserve is preserved. No partition or WinRE changes were made. The read failure may be transient, so this deferral is not retry-suppressed.`** — Fail-closed resize-target volume-read check. `RetrySuppressible = $false`; the marker is not written; the next run retries naturally.
- **`Pre-shrink free-space check failed: shrinking OS partition (C:) by <n> MiB would leave only <m> GiB free, below the 3 GiB minimum. …`** — The measured projected free space on C: after the planned shrink would fall below 3 GiB. `RetrySuppressible = $true`; the marker is written.
- **`Pre-destructive shrink of OS partition (C:) failed after all retries. Existing WinRE registration and recovery partitions remain intact; deferring without OS-fallback.`** — All three shrink attempts (immediate, sleep-10s, defrag) failed. `RetrySuppressible = $true`; the marker is written.
- **`OS partition (C:) did not land at the planned size; preserving the old recovery route and deferring`** — The shrink returned success but the post-resize verification failed. `RetrySuppressible = $true`; the marker is written.
- **`Resize rounding leaves only <n> MiB for a <m> MiB bucket; preserving the old route and deferring`** — The actual post-resize geometry leaves less space than the plan's bucket needs. `RetrySuppressible = $true`; the marker is written.
- **`WinRE is Enabled but its registered location (<location>) could not be resolved to a partition. The delete-last ordering cannot protect the active partition, and route restoration cannot be attempted if a later deletion fails. Refusing to begin the destructive sequence. No partition or WinRE changes were made.`** (v46 patch 2) — The active WinRE route could not be resolved to a partition. `Reason = "active WinRE location could not be resolved"`. Delete-last ordering and route restoration both depend on knowing which partition is active; without it, no partition is protected and a mid-loop failure could leave the machine with no working recovery route. The guard fires ahead of the pre-shrink and ahead of `reagentc /disable` (v48 patch 1 placement), so the machine is left with WinRE still `Enabled` and the old recovery partition intact. `RetrySuppressible = $false`; the marker is not written. See "The active WinRE route could not be resolved to a partition" below.
- **`Registered WinRE source changed during candidate preparation - aborting before /disable. Restoring OS partition (C:) to its captured size; no partitions have been deleted.`** (v47 patch 1) — The pre-`/disable` race detector fired at the `Ensure-AdequateRecoveryPartition` site. `Reason = "registered source changed before disable"`. The abort happens after the pre-shrink but before any partition is deleted, so C: is restored to its captured size and the old WinRE route is intact. `RetrySuppressible = $false`; the marker is not written. See "The pre-`/disable` race detector fired" above.

**What to do next**

1. **Capacity.** Check the named volume. The planned shrink must leave at least 3 GiB free there. Free space or move files off that volume. The manager checks again on the next attempt. Free space alone cannot guarantee a successful shrink.
2. **Layout.** Use the harness's **System diagnostic** to identify any oversized recovery partitions or [intervening data partitions](#the-intervening-anchor-plan-rejected-the-layout-v48-patch-1). The manager preserves recovery-typed partitions over 2 GiB. Changing a volume label does not alter its partition type. Do not delete or retype a partition based on its name or size.
3. **Storage read, resize or verification failure.** Check the disk and volume status. For an unreadable [registered location](#the-active-winre-route-could-not-be-resolved-to-a-partition-v46-patch-2) or a [changed image](#the-pre-disable-race-detector-fired-v47-patch-1), resolve that problem first.
4. **Retry.** Once the cause is resolved, run Repair. If the decision is `RETRY BACKOFF`, observe the retry time in the summary. A pending operation will recheck the disk and its saved candidate before continuing.

**About the marker.** In v50 patch 5, `C:\Recovery\OEM\winre_partition_deferred.json` can record a `Capacity` or `Execution` refusal. Only a matching execution marker with a valid future `RetryAfterUtc` within one hour delays the pending attempt. Legacy and capacity markers do not block fresh assessment. Do not routinely delete the state file or marker. Preserve the [pending record and image](#a-pending-deployment-needs-review-v50-patch-5).

### The active WinRE route could not be resolved to a partition (v46 patch 2)

Windows reports WinRE as enabled, but the manager cannot safely identify the active recovery partition. A stale registration, a missing disk, a storage query failure or an unsupported location can produce this result. An enabled status alone does not prove that the image is readable.

The partition planner can log `WinRE is Enabled but its registered location (...) could not be resolved to a partition` before shrink and deletion. A pending operation can refuse earlier or during verification. Check the [exit code](exit-codes.md) and the detailed log for the stage reached.

1. In an administrator terminal run `reagentc /info` and record **Windows RE location**. The manager recognises drive-letter, GLOBALROOT and volume GUID paths with the recovery folder. An invalid nonempty path or an enabled route with an empty location cannot be rescued by a stale registry path.
2. In the harness, run **1 — System diagnostic**. Compare the registered disk, partition and folder with the available volumes. A recognised string can still refer to a missing or inaccessible disk. Do not guess a replacement path or pick a partition by its label.
3. If a [pending operation](#a-pending-deployment-needs-review-v50-patch-5) exists, preserve it. Otherwise, resolve temporary storage errors and preview again. If the location still fails, [report the problem](#reporting-a-bug) with redacted command output and the Windows build.

## The intervening-anchor plan rejected the layout (v48 patch 1)

**Symptom.** The run exits with code 2 (`EXIT_WARNING`). The old recovery partition is intact; no partition was touched.

**Log signatures.** One of the following appears in the log, always prefixed by the plan summary line:

```
[WARN] Dedicated recovery partition plan rejected: <specific anchor failure>. No partition or WinRE changes were made.
```

or, for the surplus case:

```
[WARN] intervening anchor is N MiB smaller than the plan requires to seat the recovery partition at the disk tail; this v48 scope does not extend the anchor (BitLocker). Manual intervention: extend the anchor to close the gap, or reduce the desired recovery partition size, then re-run.
```

or, for the multi-intervening case:

```
[WARN] recovery-typed partitions exist beyond the intervening anchor's recovery cluster; this layout is not supported (intervening: ...).
```

**Cause.** The v48 patch 1 intervening-anchor path handles the `C: | D: | Recovery` layout within a deliberately narrow scope: exactly one non-recovery data partition between C: and the type-coded recovery cluster, and the anchor must validate against nine read-only conditions (on the OS disk, not C:, not a recovery-typed partition, not EFI/MSR/system/reserved, NTFS, accessible for resize, sufficiently large, shrinkable from the right with sufficient free space, no unexpected intervening geometry). The scope does not extend the anchor, does not move partitions, and does not handle multiple intervening partitions.

**The anchor-validation failures are:** anchor is an EFI System Partition; anchor is a Microsoft Reserved Partition; anchor is a system/boot partition; anchor has no readable volume; anchor filesystem is not NTFS; anchor has no drive letter; anchor encryption state is indeterminate; anchor is BitLocker-locked; anchor supported-size query failed; planned anchor size is zero or negative; planned anchor size is below the anchor's supported minimum.

**The surplus case** fires when the recovery partition being reclaimed is **larger** than the new bucket size. The plan cannot seat the new recovery partition at the disk tail without extending the anchor, and the v48 scope forbids extending the anchor because a BitLocker-encrypted anchor is not safely growable via `Resize-Partition` alone.

**The multi-intervening case** fires when there are two or more non-recovery partitions between C: and the recovery cluster (`C: | D: | E: | Recovery`). This was already a deferral under v47; v48 keeps the deferral and enriches the reason with `Format-PartitionRef` entries.

**Resolution.** Run `scripts\Test-WinRE.ps1` Option 1 to identify the exact partition the plan rejected. The log names the disk number, partition number, size, label, and type code for each candidate. Depending on the reason:

- **Anchor is EFI/MSR/system/reserved:** the intervening partition is not a data partition; the layout is out of scope. Resolve manually, or file a bug if the classification seems wrong.
- **Anchor filesystem not NTFS / no readable volume:** the anchor's filesystem is not supported by the current scope.
- **Anchor has no drive letter:** the anchor needs a drive letter for the plan to verify BitLocker state. Assign one manually, then re-run.
- **Encryption state indeterminate or volume locked.** Confirm the status with the disk owner or administrator. Do not weaken encryption to bypass the check.
- **Supported-size query failed.** Check the disk and volume before retrying.
- **Surplus or multiple intervening partitions.** The planner will not extend an intervening partition or move partitions. Have the layout reviewed. See [recovery partition planning](recovery-partition.md).

After correcting the cause, preview again and follow the [pending deployment guidance](#a-pending-deployment-needs-review-v50-patch-5) when applicable. Changing the recorded deployment identity cannot make an unsupported layout safe.

**Field status.** The intervening-anchor happy path is field-verified on the AMD Ryzen 7 5825U that motivated it. The multi-intervening and surplus rejections have not been exercised on physical hardware. If you see one of them, please capture the full log and file a bug.

## The offline fallback deferred because `LocalInputsId` did not match (v48 patch 1)

**Symptom.** The machine is offline (or the manifest host is unreachable). The run exits with code 2 (`EXIT_WARNING`). The machine is unchanged: no WIM deployed, no partition touched, WinRE not disabled, no state file written.

**Log signature.**

```
[WARN] Offline fallback: stored LocalInputsId <stored-hash> does not match the current locally-computable inputs <current-hash>. A hardware or OS input changed while the machine was offline; the stored DesiredStateId no longer describes this machine. Deferring rather than taking the fast path on a stale DSI. Bring the machine online so a fresh manifest can be fetched and a new DesiredStateId computed.
```

**Cause.** The offline fallback trusts the state file's stored `DesiredStateId` without recomputing it, but as of v48 patch 1 it also recomputes a `LocalInputsId` hash over the three locally-observable deployment inputs (hardware identity, OS build, CPU vendor/generation) and compares it against the stored value. A mismatch means a locally-observable input changed while the machine was offline — a CPU swap, a BIOS update that flipped VMD (visible via the CPU vendor/generation component), a Windows build change, or a motherboard replacement. The stored `DesiredStateId` describes a machine that no longer exists, so the run refuses to take the fast path on it.

**This is a protective deferral.** The offline fallback's original design trust boundary was "trust the state file if the local safety checks pass"; the v48 patch 1 field bounds that trust to a hash over the inputs the script can still see. The machine is unchanged and healthy; the DSI is simply stale.

**Resolution.** Bring the machine online. The next scheduled run with network recomputes the `DesiredStateId` from a fresh manifest and either converges on the fast path (if no deployment input actually changed) or performs the full-update pass (if one did). No manual intervention is required. If the machine is expected to remain offline, the correct state is the current one: the machine defers with `EXIT_WARNING` until network is available.

**Diagnostic steps.** To see what changed:

```powershell
Get-Content "$env:SystemDrive\Recovery\OEM\winre_state.json" | ConvertFrom-Json | Select-Object DesiredStateId, LocalInputsId, LastUpdated
```

The harness reports the computed `LocalInputsId` in Option S alongside the stored value, so a field engineer can see the mismatch without running production.

## The backup action failed (v49)

**Symptom.** The run invoked with `-Action Backup -BackupPath <dir>` exits with a non-zero code. No changes were made to the machine's partitions, WinRE registration, or BitLocker state — the backup operation is non-destructive. The backup directory may be incomplete (a WIM without a `backup.json`, or neither file).

**Log signature.** The backup action logs its decisions and the specific failure:

```
[INFO]  Backup destination: <destination-path>
[INFO]  Backup source WIM: <source-wim-path>
[ERROR] Backup cannot proceed: <reason>              (pre-flight refusal: no registered location, no readable winre.wim, destination not writable, destination drive letter unresolvable, insufficient destination free space)
[ERROR] Backup copy failed: <error>                 (copy failure)
[ERROR] Backup copy hash verification failed (source=<source-hash>, dest=<dest-hash>).   (hash mismatch — the partial copy is removed)
[WARN]  Backup sidecar write failed: <error> - the WIM is present and verified; sidecar is metadata only   (exit 2; the WIM backup is usable)
```

**Cause.** The v49 backup action captures a byte-for-byte copy of the currently registered WinRE WIM plus a sidecar `backup.json` recording the source hash, size, and DISM servicing metadata. It may temporarily assign a drive letter to access a WIM registered through a GLOBALROOT/volume path. Common failure points:

- **The currently registered WIM cannot be read.** `reagentc /info` reports a location but no readable `winre.wim` is there, or the file is ACL-denied.
- **The destination directory is not writable** by the running account, or does not exist and cannot be created.
- **The source hash and the copy hash do not match** — the same class of failure the copy-integrity check catches in the rebuild pipeline.
- **A drive letter could not be assigned** to reach the registered location (all available candidate letters exhausted, mapped network drive conflict, or the disk is offline).
- **The destination drive letter does not resolve to a known local or mapped drive** (v50). The v50 patch 1 free-space preflight runs before the destination directory is created and bails out when the destination drive letter does not resolve. The log line reads `Backup cannot proceed: destination drive letter <letter> in <path> does not resolve to a known local or mapped drive.` This usually means the destination was specified with a drive letter that is not currently mounted, or a mapped network drive that is not currently connected.
- **The destination volume has insufficient free space** for the WIM plus the 100 MiB margin (v50). The v50 patch 1 free-space preflight refuses when the available free space is less than the source WIM's size plus 100 MiB. The log line reads `Backup cannot proceed: destination <destRoot> has insufficient free space (<n> MiB free, need <n> MiB). No backup was written.` The preflight uses `Get-Volume` for a local drive and `Get-PSDrive` for a mapped network drive; if neither resolves, the check is skipped and the copy proceeds with any space-related failure surfaced by `Copy-Item`.

**Resolution.**

1. **Read the failure line.** It names the specific point of failure.
2. **Unreadable WIM.** Check `reagentc /info` and the diagnostic in the same administrator context. An unlocatable image may be missing or inaccessible. Without a readable registered image the manager cannot capture a backup.
3. **Destination unavailable.** Verify that the running account can create the backup folder and write to it.
4. **Hash mismatch.** Do not use a copy that failed verification. Check whether Windows Update or another tool was replacing the source, and check the destination storage before retrying.
5. **No drive letter available.** Check [drive letter usage](#drive-letters-exhausted) before changing any mappings.

6. **For a destination drive letter that does not resolve (v50),** verify the drive letter is currently mounted. A mapped network drive that is not currently connected, or a drive letter that was assigned to a removable volume that is no longer present, produces this refusal. Reconnect the drive, or specify a different destination via `-BackupPath`.

7. **For insufficient destination free space (v50),** free space on the destination volume, or choose a different destination via `-BackupPath`. The required space is the source WIM's size plus a 100 MiB margin. The log line names both byte counts (`<n> MiB free, need <n> MiB`) and the `Backup free-space check:` line immediately above names the destination free-space source (`Get-Volume` or `Get-PSDrive`).

**Field status.** This action is new in v49. The maintainer wants field data on which failure modes actually fire. If you see a backup failure, capture the full log and file a bug per the [Reporting a bug](#reporting-a-bug) section.

## The restore action failed (v49)

**Check the summary first.** Restore needs an existing registered location. It cannot recreate a deleted recovery partition. If a [pending deployment](#a-pending-deployment-needs-review-v50-patch-5) owns the recovery files, resolve it with Repair first.

| What the log says | What to do |
|---|---|
| `Restore cannot proceed` | Read the reason. Choose the specific backup folder containing `winre.wim`, then check the current registration with `reagentc /info`. Use Repair to establish a usable route if necessary. |
| `Target already matches the backup WIM` | Exit **0** means the image already matches. WinRE status and registration stay as they were. If WinRE is disabled, preview Repair. |
| `Restore failed: the target WIM replacement did not complete` | Exit **3**. Check the rollback hash and re-enable result. The original bytes may be unchanged, restored, or unverified. Do not assume rollback succeeded. |
| `Restore failed at reagentc /setreimage` | Exit **3**. The WIM was replaced but registration failed. Check the actual location before retrying. |
| `Restore: WIM replaced but reagentc /enable returned` | Exit **2**. The image is in place but enablement failed. Investigate the target before running Repair. |
| `REBOOT_REQUIRED` | Exit **1**. Save your work, restart and check `reagentc /info`. |

**Check the backup.** A readable `winre.wim` is required. `backup.json` is optional. A missing or unparseable sidecar cannot supply a reference hash. If a parsed `SourceWimHash` is present, a mismatch is fatal. To check a manager backup with a sidecar, change the example folder to your own.

```powershell
$folder = 'D:\WinRE-Backups\2026-10-09_143000'
$b = Get-Content -LiteralPath (Join-Path $folder 'backup.json') -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
if (-not $b.SourceWimHash) { throw 'No reference hash in backup.json' }
(Get-FileHash -LiteralPath (Join-Path $folder 'winre.wim') -Algorithm SHA256).Hash -eq $b.SourceWimHash
```

A match checks consistency with the sidecar. Use only trusted backups. If a replacement or registration failed, preserve the logs and check the [temporary resume task](#the-temporary-resume-task-is-still-registered-v49). If present and functional, the task starts **Repair**, which does not replay the original Restore command.

## A pending deployment needs review (v50 patch 5)

**Symptom.** The summary reports `PENDING DEPLOYMENT` or a deferral with retained recovery material. The record is `%ProgramData%\OEM\WinRE-Manager\pending-deployment.json`. Its protected candidate is `%ProgramData%\OEM\WinRE-Manager\PendingDeployment\pending.wim`. A verified last-resort `OS-FALLBACK` result also retains the `Registered` record and candidate. Check for a usable resume task because registration can fail.

**What it means.** The manager has pinned expected image bytes for an incomplete transition. The record survives DSI changes and ordinary servicing scratch cleanup. `Prepared`, `MutationStarted`, `Copied`, `Registered` and `Verified` are persisted observations, not guarantees about the route now present. Even a `Verified` record can remain when state persistence or record retirement fails.

**Resolution.** Keep the record, candidate and logs together. Read the first specific error rather than resetting the state files. Resolve the named capacity, topology, source-integrity, trust, registration or state-write condition, then re-run Repair or allow the resume task. Resume verifies current disk/volume identity and bytes before acting; it does not blindly replay old partition numbers.

An untrusted, malformed or unreadable existing record causes refusal. A missing or changed candidate also causes refusal; supplying a different WIM under the same name does not satisfy the original accepted hash. If source bytes cannot be recovered, use a separately verified backup or Windows recovery media and review the actual disk layout before manual repair.

A good new dedicated route can remain active while persistence cleanup needs attention. The manager must retain that route and its recovery material rather than restore an older location merely because the journal or state write failed. Conversely, restoring C: or an anchor to its former size does not restore a deleted recovery partition. A fatal outcome after mutation needs investigation; it is not proof of safe fallback.

Before downgrading to a release that does not understand the journal, resolve the pending operation and preserve a disk image or other appropriate recovery material. Reverting the script does not reverse physical partition changes.

## Restore or backup cleanup refused unexpected content (v50 patch 5)

RestoreWork cleanup accepts the expected rollback WIM only. Backup cleanup accepts `winre.wim` and optional `backup.json` in the selected direct child of a discovered backup root. Both refuse unexpected files, subdirectories and reparse points before deleting expected files individually. Backup cleanup also checks ancestry and rechecks inventory before each deletion; these checks reduce races without promising an atomic transaction.

Inspect the exact refused path and contents. Retain anything whose purpose is unknown and move operator-owned unrelated content only after reviewing it. A failed cleanup can leave files for inspection; it does not authorize a recursive deletion. Cleanup's `-NonInteractive` path is listing-only, including the no-backups case.

## The temporary resume task is still registered (v49)

**Symptom.** A scheduled task named `WinRE Manager - Resume` is present on the machine outside of an in-flight Repair or Restore run. The task was registered by a previous run and was not deleted on that run's completion, which means the previous run was interrupted — by Ctrl+C, by a hard kill, by a reboot mid-run, or by an unhandled exception.

**Log signature.** The task's lifecycle is logged at registration, at re-registration, and at clean-completion removal:

```
[INFO] Registered temporary resume task 'WinRE Manager - Resume' (boot +1m, one-shot T+1h); it will be removed on clean completion
[WARN] Found an existing 'WinRE Manager - Resume' task; re-registering with -Force (this is expected when the resume task re-registers itself, and is the recovery path when a previous run was interrupted)
[INFO] Removed temporary resume task 'WinRE Manager - Resume'
```

If the task could not be registered, or if the compiled Ctrl+C delegate could not be:

```
[WARN] Could not register the temporary resume task 'WinRE Manager - Resume': <error> - the repair pipeline will proceed without self-healing
[WARN] Could not register the Ctrl+C handler for the resume task: <error> - Ctrl+C will proceed through the normal cleanup path and the task will be removed
```

Under gist-bootstrap or paste-into-console invocation (no `$PSCommandPath`):

```
[INFO] Register-ResumeTask: script was not invoked from a file (`$PSCommandPath is not populated; this is the gist-bootstrap or paste-into-console case). Skipping the temporary resume task - the repair pipeline itself is unaffected.
```

On clean completion the task is deleted; on interruption it is preserved.

**Cause.** Live Repair and Restore attempt temporary-task registration when the script path and staging checks permit it. Patch 5 retains recovery material and a registered task while a pending operation remains unresolved. Pending-record validation fails closed; pending deployment arms retention before target work and releases it only after the destination and durable state are verified. Restore failures, the outer exception handler and unresolved owned-mount cleanup can also request retention.

The `finally` block combines `$Script:ResumeTaskShouldPersist` with the compiled `[WinRECancelKeyProbe]::ShouldPersist` Ctrl+C signal. The compiled signal is needed because PowerShell can run `finally` while bypassing `catch` on Ctrl+C, and the event callback cannot safely mutate PowerShell session state. If a hard kill or reboot prevents `finally` from running, an already registered task remains without consulting either signal.

Task presence is a recovery signal, not a count of interruption classes or proof that every registration succeeded. Read the current log and pending record to identify the unresolved operation. See the [retention contract](state-and-idempotency.md#the-temporary-resume-task).


**Resolution.**

1. **Preserve the task and the files it depends on.** When registered, the task has a startup trigger delayed by one minute and a one-time trigger one hour after registration. A scheduled trigger does not guarantee that recovery completed.

2. **To inspect the task:**

   ```powershell
   Get-ScheduledTask -TaskName 'WinRE Manager - Resume' -ErrorAction SilentlyContinue | Format-List TaskName, State
   schtasks /query /tn "WinRE Manager - Resume" /v /fo list
   ```

   Check the action, last run time and result. A task showing `Ready` may already have run.

3. **To preview the next run**, use `WinRE.ps1 -DryRun`. An existing pending deployment takes precedence over a servicing checkpoint. Its preview identifies the pending operation without exercising a live retry.

4. **If the task reappears**, identify the first failure in each run. Review the [pending deployment record](#a-pending-deployment-needs-review-v50-patch-5) or [Restore result](#the-restore-action-failed-v49).

If the manager ran without a script path, or staging failed, automatic recovery is not assured. Inspect the actual task and staged copy. A failed Ctrl+C probe prevents Ctrl+C alone from requesting retention. Other persistence conditions still apply.

**Evidence.** The [Hyper-V interruption test](testing.md#recorded-hyper-v-validation) verified one automatic SYSTEM boot-task recovery after forced termination following deletion. It did not test every interruption phase or persistent fault.

## The temporary resume task was not registered because staging failed (v50 patch 3)

**Symptom.** The run completes normally, but the log shows a WARN line stating the resume task was not registered because the running script could not be staged to a trusted location. The run summary's "Changes NOT made" list includes a line naming the reason. The repair pipeline itself is unaffected — the run proceeds without the self-healing hook.

**Log signature.** The generic skip line, always preceded by one or more specific staging-failure lines:

```
[WARN] Register-ResumeTask: could not stage the running script to a trusted location. Skipping the temporary resume task; the repair pipeline itself is unaffected.
```

The specific failure lines (one or more, immediately above the generic line):

```
[WARN] Resume-script staging: could not create C:\Recovery\OEM\Resume with a strict DACL: <error> - refusing to register the resume task
[WARN] Resume-script staging: could not copy <src> to <dst>: <error>
[WARN] Resume-script staging: hash mismatch after copy (source=<src-hash>, staged=<dst-hash>) - refusing to register the resume task
[WARN] Resume-script staging: staged file <path> is not trusted after staging - refusing to register the resume task
[WARN] Resume-script staging: staging directory <path> is not trusted after staging - refusing to register the resume task
[WARN] Resume-script staging: could not clear stale staging directory <path>: <error>
```

On the normal path (staging succeeds), the log shows the success line at startup:

```
[INFO] Resume-script staging: staged <src> -> C:\Recovery\OEM\Resume\WinRE.ps1 (SHA256=<hash>)
[INFO] Registered temporary resume task 'WinRE Manager - Resume' against staged copy 'C:\Recovery\OEM\Resume\WinRE.ps1' (boot +1m, one-shot T+1h); it will be removed on clean completion
```

On the self-staging short-circuit (the resume task itself firing and re-invoking the script from the staged path):

```
[INFO] Resume-script staging: running from the staged copy (<path>); reusing it
```

**Cause.** The v50 patch 3 resume-script staging design stages the running script to `C:\Recovery\OEM\Resume\WinRE.ps1` under an explicit DACL (SYSTEM and Administrators FullControl, inheritance disabled), byte-verifies the copy against the source, re-verifies the staged file and its directory with `Test-PathTrustedForSystem`, and registers the task against the staged copy. Staging failure at any step skips the resume task.

This design replaced the v50 patch 1 resume-task protected-path guard, which refused to register the task whenever the invoking script lived in a directory a non-admin could write. That guard (and the v50 patch 3 first-revision three-path `Test-PathTrustedForSystem` check that replaced it) shipped a false positive on every development checkout: any script running from a path a non-admin could write was refused, so an interrupted run (WinRE disabled, old recovery partition deleted, deployment incomplete) had no automatic recovery hook. The staging design preserves the security property the guard aimed at — the SYSTEM task's execution target cannot be modified by a non-admin after staging — without the false positive.

The residual — a non-admin who modifies the running script *before* this elevated process stages it — is not a new exposure: the process is already executing that script elevated.

**This is expected behavior when the staging directory cannot be created with the strict DACL, the copy fails, or the staged file fails the final trust check.** The standard `C:\ProgramData\OEM\` location with default ACLs does not trigger any failure branch; the standard path stages successfully.

**Resolution.**

1. **Read the specific WARN line.** The staging failure lines above the generic skip line name the exact step that failed.

2. **For a staging-directory creation failure** (`could not create ... with a strict DACL` or `could not clear stale staging directory`), inspect `C:\Recovery\OEM\Resume`:

   ```powershell
   Get-Acl -Path 'C:\Recovery\OEM\Resume' -ErrorAction SilentlyContinue | Format-List
   ```

   The staging design clears any stale staging directory from a previous interrupted run before recreating it. If the clear fails (a process holds a handle to the directory, or the ACL denies deletion), the staging fails. Remove the directory manually if it exists, and re-run. The directory, when present, should be owned by SYSTEM or Administrators with an explicit DACL (no inherited ACEs).

3. **For a script-copy failure** (`could not copy ...`), the source script may be locked by an editor or another process. Save any pending edits, verify the script's own path is not in use, and re-run.

4. **For a hash mismatch** (`hash mismatch after copy`), the source script was replaced by the OS between the copy and the hash verification, or an antivirus/EDR product altered the copied file in place. Re-run; if the mismatch recurs, add `C:\Recovery\OEM\Resume` to the AV/EDR exclusion list.

5. **For a final-trust-check failure** (`staged file ... is not trusted` or `staging directory ... is not trusted`), the DACL that the staging design applied at creation was subsequently altered. This is rare; investigate what process modifies ACLs under `C:\Recovery\OEM`. Re-run after resolving.

6. **Do not bypass the staging design.** The design ensures the SYSTEM task's execution target is writable only by SYSTEM and Administrators. The repair pipeline itself is unaffected — the run proceeds without the self-healing hook. Bypassing the check would reintroduce the security property the design protects.

**Field status.** The success path was field-verified on the project's ASUS desktop test machine on 2026-10-14: the running script was staged, SHA256-verified, registered against the temporary resume task, and removed with its staging directory on clean exit. The failure branches — staging-directory creation, script copy, hash verification, stale-directory clear, and the self-staging short-circuit — are code-inspected only and have not been exercised in the field.

## The Step 5 deployment refused because the WinRE status was indeterminate (v50 patch 4)

This heading preserves the name of the patch 4 guard for historical logs. Patch 5 replaced its inline Step 5 implementation with status checks in `Main` and `Invoke-PendingWinREDeployment`.

**Symptom and current signatures.** Direct status refusals return code 3 (`EXIT_FATAL`). Look for one of these summary fields; they are logged at INFO as part of the run summary:

```
[INFO] Why:            WinRE status is indeterminate; refusing repair before fast-path, enable-only or servicing decisions
[INFO] Why:            WinRE status is indeterminate; no target preparation or route switch attempted
[INFO] Why:            WinRE status became indeterminate during verification; no target preparation attempted
```

Later pending-deployment rechecks can instead log:

```
[ERROR] Pending deployment stopped: Current WinRE route cannot be verified before target preparation.
[ERROR] Pending deployment stopped: WinRE status became indeterminate before the route switch.
```

Catch branches for a verified new route or a different registered image return fatal 3; the earlier pre-mutation source-change refusal returns warning 2. Otherwise, those caught failures return warning 2 only when no geometry-restore failure is recorded and either the previous route is verified or the journal remains `Prepared`; otherwise they return fatal 3. An unresolved operation retains its independent candidate and journal and preserves a registered resume task. Earlier attempts may already have changed partitions; refusal before work on this attempt does not mean the machine is unchanged.

**Cause.** `Get-WinREState` could not establish `Enabled` or `Disabled`, or a later status/route recheck failed. Common causes are translated `reagentc` status text, a changed output format, or a failed `reagentc /info` command. The pending-deployment function arms retention on entry, before these checks. This preserves the fail-closed behavior introduced by patch 4 without its old variable names or log signature.

**Resolution.** Capture raw `reagentc /info` output, the OS UI language, the full manager log and any pending-operation record. Resolve the query/parser failure before retrying. A transient failure may clear; a structural mismatch will recur on the next boot-task attempt. Do not delete the protected candidate or journal, or force `/disable` or `/enable`, to bypass an unknown recovery state. If staging or task registration failed, automatic resume is not assured. Inspect the actual task and staged script; a still-valid earlier task may remain.

**Field status.** The recorded hardware/VM runs do not establish these indeterminate-status branches. Report the raw native output and observed exit code if one occurs.

## The resume-script staging warned or refused (v50 patch 4)

**Symptom.** Two distinct sub-cases, both concerning the resume-script staging setup. Neither aborts the repair pipeline — both leave it running without the self-healing hook (sub-case A) or running normally with an informational WARN (sub-case B).

- **Sub-case A (staging directory could not be safely cleared):** a previous run left a staging directory at `C:\Recovery\OEM\Resume` that `Remove-StagingDirectorySafely` refused to delete. The resume task is not registered.
- **Sub-case B (warn-only parent chain):** the staging directory is being created or has been created, but `C:\Recovery\OEM` or `C:\Recovery` fails the SYSTEM trust policy. The resume task IS registered; the warning is informational.

**Log signature (sub-case A).**

```
[WARN] Resume-script staging: could not safely clear stale staging directory C:\Recovery\OEM\Resume (unexpected contents, reparse point, non-directory path, or removal failure) - refusing to register the resume task
[WARN] Register-ResumeTask: could not stage the running script to a trusted location. Skipping the temporary resume task; the repair pipeline itself is unaffected.
```

**Log signature (sub-case B).**

```
[WARN] Resume-script staging: parent directory '<anc>' does not satisfy the SYSTEM trust policy. The resume task will still register; this is a warning, not a refusal. Residual risk: a local user with write access to this parent could replace the staged directory between task registration and task execution. To fully close that class, secure the parent chain with a policy-appropriate ACL.
```

The `[INFO] Resume-script staging: staged <src> -> C:\Recovery\OEM\Resume\WinRE.ps1 (SHA256=<hash>)` line still appears on sub-case B — the staging succeeded, only the parent chain has a warning.

**Cause.** The v50 patch 4 staging lifecycle hardening adds two new behaviors:

- `Remove-StagingDirectorySafely` refuses reparse points, subdirectories, unexpected content, or a non-directory path. The refusal avoids recursive deletion of unexpected content. Isolated Windows PowerShell 5.1 junction probes preserved target files; they did not demonstrate the previously proposed target-deletion exploit.
- The warn-only parent-chain trust check logs but does not refuse. A strict check would disable self-healing on machines where the parent ACL is imperfect; the field observation on the project's ASUS test machine (2026-10-19) showed `C:\Recovery\OEM` user-owned, and the warning is the correct response rather than a refusal. The residual — a local user with `Modify` on the parent chain can replace the staged directory between task registration and task execution — is documented in [SECURITY.md](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/SECURITY.md) and accepted rather than closed.

**Sub-case B is expected on the project's ASUS test machine** and on any machine whose `C:\Recovery\OEM` or `C:\Recovery` is user-owned or has a permissive inherited ACE. It does not indicate a bug.

**Resolution (sub-case A).** Inspect the staging directory:

```powershell
Get-Item C:\Recovery\OEM\Resume -Force -ErrorAction SilentlyContinue | Format-List Name, Attributes, PSIsContainer
Get-ChildItem C:\Recovery\OEM\Resume -Force -ErrorAction SilentlyContinue
```

Expected contents: a single file named `WinRE.ps1` (from a previous staged run), or nothing (no stale directory). Anything else — a subdirectory, a junction, a different filename — is what caused the refusal.

Common causes of sub-case A:

- A previous staging attempt left an unexpected file or subdirectory (rare; the staging design writes only `WinRE.ps1`).
- A reparse point (junction or symlink) was substituted for the staging directory.
- The staging directory is currently held open by another process (an antivirus scanning the file, or an editor).

Resolve by removing the unexpected content manually after verifying it is safe:

```powershell
# Only if you are certain the content is not legitimate.
Remove-Item C:\Recovery\OEM\Resume -Recurse -Force
```

Then re-run the script. The next staging attempt will create the directory cleanly.

**Resolution (sub-case B).** The warning names the specific parent directory. To close the residual risk, secure the parent chain with a policy-appropriate ACL:

```powershell
takeown /f "C:\Recovery\OEM" /a
icacls "C:\Recovery\OEM" /setowner "NT AUTHORITY\SYSTEM"
icacls "C:\Recovery\OEM" /inheritance:r /grant:r "NT AUTHORITY\SYSTEM:(OI)(CI)F" "BUILTIN\Administrators:(OI)(CI)F"
```

The exact command depends on the ACL policy in force on the machine. The goal is that no non-admin principal holds a modify-capable right on the parent chain. If the machine's policy requires a different owner, the warning remains informational; the residual is accepted, not closed, per [SECURITY.md](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/SECURITY.md).

**Field status.** Sub-case B has been field-exercised on the project's ASUS test machine on 2026-10-19 (the warning fired on the user-owned `C:\Recovery\OEM`, staging proceeded, and the task registered and cleaned up correctly). Sub-case A is code-inspected only — no field run has hit a `Remove-StagingDirectorySafely` refusal.

## The resume-task staging lifecycle flags forced a fatal exit (v50 patch 4)

**Symptom.** The run exits with code 3 (`EXIT_FATAL`) at `Main`, before any destructive repair work. The staging path could not be verified as safe AND an existing `WinRE Manager - Resume` task could not be positively confirmed as removed.

**Log signature.** Either of:

```
[ERROR] Register-ResumeTask: staging path is not verifiable as safe
[WARN] Existing 'WinRE Manager - Resume' task is still present after remove attempt - cannot confirm absence; refusing to proceed
[ERROR] FATAL: the resume staging path could not be verified as safe AND an existing 'WinRE Manager - Resume' task could not be confirmed as removed. Refusing to proceed into destructive repair work with an unverified SYSTEM task potentially registered against untrusted content.
```

or the enumerate-failure variant:

```
[ERROR] Cannot enumerate scheduled tasks to verify whether 'WinRE Manager - Resume' remains registered: <error> - refusing to proceed
```

**Cause.** Two script-scope flags track staging safety: `$Script:ResumeStagingTaskInvalid` (set at entry to the staging touch-region, cleared only on a verified success return) and `$Script:ResumeTaskCompromiseUnresolved` (set only when `$Script:ResumeStagingTaskInvalid` is set AND existing-task removal cannot be positively confirmed). `Main` exits FATAL when `$Script:ResumeTaskCompromiseUnresolved = $true`, before any destructive repair work.

The reasoning: continuing into destructive repair with an unverified SYSTEM task potentially registered against untrusted content is worse than refusing. The task executes as SYSTEM at the highest run level; if it is registered against a script whose staging could not be verified, the task is a potential SYSTEM-level code-execution vector. The guard refuses rather than proceed.

**Resolution.** Investigate the leftover task and the staging directory:

1. **Check the task's presence and state:**

   ```powershell
   Get-ScheduledTask -TaskName 'WinRE Manager - Resume' -ErrorAction SilentlyContinue | Format-List TaskName, State
   schtasks /query /tn "WinRE Manager - Resume" /v /fo list
   ```

2. **Inspect the staging directory:**

   ```powershell
   Get-Item C:\Recovery\OEM\Resume -Force -ErrorAction SilentlyContinue | Format-List Name, Attributes, PSIsContainer
   Get-ChildItem C:\Recovery\OEM\Resume -Force -ErrorAction SilentlyContinue
   ```

3. **If both are safe to remove** — the task is either absent or a leftover from an interrupted prior run, and the staging directory is either absent or contains only `WinRE.ps1` — remove them manually:

   ```powershell
   Unregister-ScheduledTask -TaskName 'WinRE Manager - Resume' -Confirm:$false -ErrorAction SilentlyContinue
   Remove-Item C:\Recovery\OEM\Resume -Recurse -Force -ErrorAction SilentlyContinue
   ```

4. **If either looks suspicious** — an unexpected file under the staging directory, a reparse point, or a task whose `Task To Run` path is not `C:\Recovery\OEM\Resume\WinRE.ps1` — investigate further before removing. A system with a SYSTEM task pointing at attacker-controlled content is a security incident, not a WinRE Manager bug; escalate accordingly.

5. **After resolving, re-run `WinRE.ps1`.** The next run's staging attempt starts from a clean state.

**What NOT to do.** Do not manually create or register the `WinRE Manager - Resume` task outside the script. The staging design registers it against a byte-verified copy with a SYSTEM/Administrators-only DACL; a manually-created task bypasses that verification and reintroduces the risk the guard exists to prevent.

**Field status.** The lifecycle flags' FATAL exit branch is code-inspected but not exercised in the field. The v50 patch 4 field run on the ASUS test machine (2026-10-19) did not trigger it — staging succeeded and the task registered cleanly.

## The wrapper's install step refused because the copy hash did not match (v49)

**Symptom.** The wrapper's install option (`WinRE-Manager.cmd`, option **5**) refused to register the permanent maintenance task because the SHA256 of the copy at `C:\ProgramData\OEM\WinRE-Manager\WinRE.ps1` did not match the SHA256 of the local source `WinRE.ps1`.
**Log signature.** This output is emitted by `WinRE-Manager.cmd`'s elevated child, to the child window — it does not go to `C:\ProgramData\OEM\Logs\WinRE-Manager.log`. On success:

```
Automatic WinRE maintenance installed.

Task:   Maintain Windows RE
Run as: NT AUTHORITY\SYSTEM
Script: C:\ProgramData\OEM\WinRE-Manager\WinRE.ps1
SHA256: <installed-copy-hash>
```

On a copy-hash mismatch the wrapper refuses to register the task:

```
Install staging hash mismatch. Source=<source-hash> Copy=<staged-copy-hash>
```

**Cause.** The installer verifies that the copied bytes match the operator's source. A mismatch can indicate a failed write, a changing source or interference with the destination. Patch 5 stages and verifies the source before publishing the installed copy, so a staging failure leaves a previous installation intact. It also rejects untrusted permissions or a reparse point in the destination path, and verifies the final file before registering the SYSTEM task.

A final-file failure reports `Installed script hash mismatch. Source=<source-hash> Copy=<installed-copy-hash>`. If publication failed, keep the reported protected staging file. Check whether the installed script survived and inspect its ownership, permissions and reparse status before relying on an existing maintenance task.

Existing `C:\ProgramData\OEM` or `WinRE-Manager` directories may contain other software's files or the backup catalogue. Have an administrator establish why the path is untrusted before repairing it. The installer leaves existing directory ownership and permissions unchanged. Repeating the installation will not resolve a permission-policy refusal. See [the installation security policy](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/SECURITY.md#scope) and [deployment](deployment.md#the-wrappers-stable-install-location-v49).

**Resolution.**

1. **Re-run the install after resolving the reported condition.** Reinstallation validates the destination and publishes a verified copy of the current source. A transient write or sharing failure may resolve on retry.

2. **If the mismatch recurs**, manually inspect the installed copy:

   ```powershell
   Get-FileHash C:\ProgramData\OEM\WinRE-Manager\WinRE.ps1 -Algorithm SHA256
   Get-FileHash .\scripts\WinRE.ps1 -Algorithm SHA256
   ```

   Compare the two hashes with the failure phase. A staging refusal may leave a valid older installed version, so a difference alone does not establish tampering. Investigate source changes, filesystem errors and relevant AV/EDR events before retrying.

3. **For a source-file issue**, verify the local `WinRE.ps1` is not open in an editor or otherwise locked. Save any pending edits and re-run the install.

4. **Do not bypass the check.** Registering the task against a copy whose hash does not match the source would defeat the point of the stable install location. If the check is firing repeatedly, the AV/EDR interference or the file-system condition is the problem to solve.

## The manager config was not trusted (v50 patch 1; extended v50 patch 3)

**Symptom.** The backup action completes successfully and writes the WIM and sidecar, but the log shows a WARN line stating the manager config at `C:\ProgramData\OEM\WinRE-Manager\manager.json` was not written because the extended trust check refused an ancestor directory or the config file itself. Alternatively, a later backup run or the `Cleanup-Backups.ps1` helper reports the config was treated as empty and no backup roots were loaded from it.

**Log signature.** Four variants, depending on the code path:

```
[WARN] Refusing to write manager config: ancestor directory '<path>' is not trusted (owner is not SYSTEM or Administrators, or a non-admin principal holds write-capable permissions). The config remains the empty default.
[WARN] Refusing to write manager config: existing config file '<path>' is not trusted (owner is not SYSTEM or Administrators, or a non-admin principal holds write-capable permissions on it). The config remains unchanged.
```

(write path — `Set-ManagerConfig`, called from `Add-ManagerBackupRoot` after a successful backup)

```
[WARN] Get-ManagerConfig: ancestor directory '<path>' is not trusted (owner is not SYSTEM or Administrators, or a non-admin principal holds write-capable permissions) - treating config as empty
[WARN] Get-ManagerConfig: config file '<path>' is not trusted (owner is not SYSTEM or Administrators, or a non-admin principal holds write-capable permissions on it) - treating config as empty
```

(read path — `Get-ManagerConfig`, called by `Cleanup-Backups.ps1` and by a later backup that reads the root catalogue)

And the underlying helper's refusal lines:

```
[WARN] Test-PathTrustedForSystem: '<path>' is owned by SID <sid>, which is neither SYSTEM nor Administrators - refusing
[WARN] Test-PathTrustedForSystem: '<path>' grants write-capable access to '<principal>' (SID=<sid>, FileSystemRights=<rights>) - refusing
```

**Cause.** The v50 patch 1 manager config ownership gate verified the ACL owner of the containing directory and its immediate parent. The v50 patch 3 extended check replaces this with the shared `Test-PathTrustedForSystem` helper: the ACL owner is SYSTEM (`S-1-5-18`) or Administrators (`S-1-5-32-544`), no Allow ACE grants a modify-capable right to a principal outside SYSTEM, Administrators, or TrustedInstaller, and the config file itself is checked in addition to the containing directory and that directory's parent. The modify-capable mask differs by object class (on a directory: `Delete | DeleteSubdirectoriesAndFiles | TakeOwnership | ChangePermissions`; on a file: those plus `WriteData | AppendData`).

The file-level check closes a pre-creation attack a directory-only check would not: a non-admin who pre-created `manager.json` inside a SYSTEM-owned directory would pass a directory-only check but is refused by the file-level check, because the planted file is owned by the attacker, not SYSTEM. The two directory levels are still checked (the stock `C:\ProgramData` ACL grants `Authenticated Users` the ability to create subdirectories, and a directory created by a non-admin principal is owned by that principal; checking only the immediate parent is bypassable on a subsequent run by a delete-and-recreate swap).

The write path runs the checks before creating the directory, so a pre-created attacker-owned parent is caught before the manager adds a child to it. An untrusted or unparseable config is treated as absent: the caller gets the empty default, an operator-initiated backup still completes without catalogue registration, and no backup roots are loaded from it.

**This is not a backup failure.** The backup WIM is written and verified; only the catalogue registration is skipped. On the read path, the cleanup helper falls back to the default root alone and reports no roots under the config.

**Resolution.**

1. **Confirm the ownership and DACL of the manager config directory, its parent, and the config file itself.**

   ```powershell
   Get-Acl -Path 'C:\ProgramData\OEM\WinRE-Manager' | Format-List Owner
   Get-Acl -Path 'C:\ProgramData\OEM' | Format-List Owner
   Get-Acl -Path 'C:\ProgramData\OEM\WinRE-Manager\manager.json' -ErrorAction SilentlyContinue | Format-List Owner
   ```

   All three should be owned by `NT AUTHORITY\SYSTEM` or `BUILTIN\Administrators`.

2. **If any directory or file is owned by something else,** take ownership and restore the correct owner. From an elevated PowerShell:

   ```powershell
   takeown /f "C:\ProgramData\OEM\WinRE-Manager" /a
   takeown /f "C:\ProgramData\OEM" /a
   takeown /f "C:\ProgramData\OEM\WinRE-Manager\manager.json" /a
   icacls "C:\ProgramData\OEM\WinRE-Manager" /setowner "NT AUTHORITY\SYSTEM"
   icacls "C:\ProgramData\OEM" /setowner "NT AUTHORITY\SYSTEM"
   icacls "C:\ProgramData\OEM\WinRE-Manager\manager.json" /setowner "NT AUTHORITY\SYSTEM"
   ```

   If the `Test-PathTrustedForSystem` refusal line names a specific principal (the `... grants write-capable access to '<principal>'` variant), inspect the DACL further:

   ```powershell
   icacls "C:\ProgramData\OEM\WinRE-Manager"
   icacls "C:\ProgramData\OEM"
   icacls "C:\ProgramData\OEM\WinRE-Manager\manager.json"
   ```

   Look for Allow ACEs granting any of `WriteData`, `AppendData`, `Delete`, `DeleteSubdirectoriesAndFiles`, `TakeOwnership`, or `ChangePermissions` (file) or `Delete`, `DeleteSubdirectoriesAndFiles`, `TakeOwnership`, or `ChangePermissions` (directory) to principals outside SYSTEM, Administrators, or TrustedInstaller.

   Then re-run the backup. The catalogue registration will succeed on the next run.

3. **If a directory or file legitimately cannot be owned by SYSTEM or Administrators** — for example, an enterprise policy requires a different owner for `C:\ProgramData\OEM` — the config will be treated as absent on every run. This is by design: the config is trusted only when the ownership chain is trusted. The machine still takes backups; the catalogue is simply not maintained.

4. **If the ACL could not be read,** investigate why `Get-Acl` failed. A network path, a reparse point, an unreadable ACL, or a transient filesystem condition are the common causes. `Test-PathTrustedForSystem` fails closed on any of these.

5. **Do not relax the guard.** The gate prevents an attacker from injecting a backup-root catalogue. The cost of a refusal is a skipped catalogue registration; the cost of bypassing the gate is a later Cleanup or Restore operating on an attacker-supplied location.

**Field status.** The extended gate accepts the stock `C:\ProgramData\OEM` ACL, confirmed by the v50 patch 3 field verification on 2026-10-14 (a backup action ran end-to-end, `manager.json` was written with `BackupRoots count=2`, and no `Test-PathTrustedForSystem:` WARN line was emitted). The refusal branches — an untrusted ancestor directory and an untrusted config file — are code-inspected only and have not been exercised in the field.

## The script exited with a rename error (concurrent instance)

**Current behaviour.** Live Repair and Restore require an exclusive handle to `C:\ProgramData\OEM\Logs\WinREManager.lock`. The file normally remains on disk. Its existence does not mean the program is running. Do not delete it to force access.

- **`Another WinRE Manager instance is already running` (exit 2).** Check the scheduled tasks and any manual, Intune or RMM launches. If another run is active, let it finish and check its outcome. A recurring error with no active instance warrants checking the log directory and filesystem.
- **`Could not set up program lock`** for another reason. Check permissions and storage. Backup may continue, but live Repair and Restore refuse without the exclusive handle.
- **`Cannot rename because item at ...\winre.wim does not exist`**. This occurred when older versions competed for the same workspace. With v50 patch 5, do not infer a lock failure from this line. Check the earliest extraction or [download error](#base-wim-download-fails), the workspace selected, the recorded script versions and other tools using it.

The test harness and preview skip this lock. For a consistent snapshot, wait until the live run ends. See [one instance per machine](deployment.md#one-instance-per-machine).

## The manifest fetch failed and the machine is offline

**Check the first network error.** A failed manifest request is different from a [base image download failure](#base-wim-download-fails). Check access to the configured manifest from the account that runs the manager. A browser test as a signed-in user does not establish access for SYSTEM.

| What the log shows | What to do |
|---|---|
| `Driver manifest unavailable and no state file exists` or state is unparseable or lacks a `DesiredStateId` | Restore network access. Ordinary first deployment requires a live manifest. Never seed the state file from a different PC. |
| `Offline fallback: stored LocalInputsId ... does not match` | Review the [local input mismatch](#the-offline-fallback-deferred-because-localinputsid-did-not-match-v48-patch-1). Reconnect before evaluating the new recipe. |
| `Offline fallback: using state file's stored DesiredStateId` | Check the final decision. Local checks can permit a fast path, enable-only work or unchanged-image relocation. A warning can reflect the missing manifest alone. |
| `Offline fallback: the machine requires a full update` | Servicing needs a live manifest. Restore access or see [self-hosting](self-hosting.md), then run Repair again. |

Offline checks cannot rediscover manifest-driven VMD changes. An existing [pending operation](#a-pending-deployment-needs-review-v50-patch-5) takes precedence over the network lookup. See [offline deployment](deployment.md#case-1--state-file-present-its-fast-path-checks-pass) for details.

## OEM or VMD injection failed (Step 3 → Step 4 pipeline gate)

**Symptom.** The script exits with code 2 (`EXIT_WARNING`) and the machine is untouched: no partition work, no WIM deployment, no `reagentc` calls, and the state file is unchanged (or absent). The difference from the Audit Mode deferral is that the run got much further — the WIM was downloaded or copied to `WorkDir`, mounted, stripped (v47 patch 1, gated by the v49 source-ownership classification), and an OEM or VMD injection attempt was made against it.

**Log signature.** The last lines of the run before exit:

```
[WARN] OEM extraction FAILED for <vendor>
```

or

```
[WARN] OEM injection failed - package INFs not found in image after injection
```

or

```
[WARN] VMD driver injection failed - VMD package INFs not found in image after injection
```

or (in the failure-branch form when the OEM or VMD download itself failed):

```
[WARN] OEM download failed
```

or

```
[ERROR] FATAL ERROR: <message>  (from the outer catch block when a VMD download throws)
```

Followed by:

```
[WARN] Checkpoint NOT advanced to step 3 - image injection did not complete; next run will retry step 3
[WARN] Image injection did not complete. Stopping before Step 4 and before any deployment. The recovery partition and WinRE registration are unchanged. Next run will retry from step 2.
```

The pipeline then exits without running `dism /Export-Image`, without touching any partition, without disabling WinRE, and without writing a state file.

**Cause.** One of the driver-injection steps in Step 3 could not demonstrate success. The strip stage that precedes injection (v47 patch 1, gated by v49 source-ownership) has its own failure modes, documented under "The strip stage failed" above; once the strip is complete or skipped, the recipe-injection step has these failure modes:

- The OEM pack download failed (network error, 404, hash mismatch on a manifest that carries a hash, or a zero-byte download that the length check rejected).
- The OEM pack extracted but produced zero INF files (the known Lenovo SCCM Package case, or a packaging error for Dell/HP).
- The OEM pack extracted and contained INF files, but `Add-WindowsDriver` produced no delta and no INF-basename match — the package's INFs are not present in the image after injection.
- A VMD driver download failed (same failure modes as the OEM download).
- A VMD driver archive extracted to a directory with zero INF files.
- A VMD `Add-WindowsDriver` produced no delta and no INF-basename match.

In every case, `$Script:ImageInjectionComplete` was set to `$false` and the pipeline gate stopped the run before Step 4.

As of v44 patch 7, the VMD extraction directory is cleared before each `7z x` invocation, so a stale INF from an earlier run can no longer satisfy the INF-basename cross-reference or the third-party-driver-count delta and mask a failed extraction. If the failure is a VMD injection failure and the log shows the fresh extraction happened (no stale-INF contamination warning), the extraction itself genuinely failed.

As of v49, the never-downgrade storage-driver check runs after injection completes and before ResetBase. If it detects that the candidate would inject a version-downgrade of a storage-class driver, the whole candidate is discarded and the run exits `EXIT_WARNING` before the storage-applicability gate. See "The never-downgrade storage-driver check discarded the candidate" above.

**Why the run stops.** A WIM with no OEM or VMD drivers is broken on hardware whose storage controller requires those drivers. On a VMD-based system the resulting WinRE cannot see the OS disk at all, and the deployed recovery environment is worse than useless — it is actively misleading. The v44 patch 1 gate prevents this class of broken deployment, where the earlier pipeline would have exported, deployed, and registered a non-functional WIM. The gate is a protective failure, not a degraded-success: the run stops before anything is committed.

**Resolution.**

1. **Read the log line above the failure.** The specific vendor, package name, or download URL is named. The most common causes are vendor-side (a moved download URL, a changed packaging format), network-side (a proxy blocking the vendor CDN), or manifest-side (a stale `driverUrl`).
2. **For an OEM pack failure**, re-run `scripts\Test-WinRE.ps1` and select Option 6 (HP), 7 (Dell), or 8 (Lenovo) depending on the vendor. The harness downloads and extracts the same pack the production script uses, against live sources, and reports the INF count. If the harness succeeds where production failed, the difference is likely transient (a network hiccup during the production run). If the harness also fails, the pack is genuinely broken or the map is stale.
3. **For a VMD driver failure**, select Option 9 in the harness. This exercises every VMD package the manifest resolves for the machine's CPU generation. A failure here means the manifest's `driverUrl` is stale or the archive format changed.
4. **If the failure is `Add-WindowsDriver produced no error output (silent rejection or no applicable drivers)`**, the package's INFs do not match any device on the image. This is the least common case and usually means the manifest is resolving a package intended for different hardware. Check the manifest entry's `match.cpuGenMin` / `cpuGenMax` against the machine's actual CPU generation. The harness's Option 1 diagnostic reports the generation and the VMD hardware presence.
5. **Fix the underlying cause** — update the manifest or map gist, correct the download URL, install a missing dependency (7-Zip, `curl-impersonate` for the Lenovo builder), or resolve the network/proxy problem.
6. **Re-run `WinRE.ps1`.** The checkpoint is already at step 2 and the `WorkDir` was cleaned by the gate (including the v44 patch 3 `base.wim` cleanup); the next run re-acquires the base WIM and re-runs injection from a clean image.

**What NOT to do.** Do not attempt to force the pipeline past the gate by editing the script. The gate is the mechanism that prevents a broken WIM from reaching the recovery partition. The pre-deployment refusal retains the previous route and state; it does not prove that either was healthy before the run. The cost of waiting is one pipeline run after the injection failure is resolved; the cost of bypassing the gate is a recovery environment that cannot see the OS disk.

**Distinguish the strip-failure abort, preserved-source handling and setup/fallback refusals by the log.** Patch 5 preservation can continue into layout repair and state persistence; it is not uniformly an unchanged-state exit with code 2. The strip-failure abort reads `Strip stage failed - candidate rejected.` The source-ownership preservation is not an abort — the run continues. The injection-failure gate reads `Image injection did not complete. Stopping before Step 4 and before any deployment.` The Audit Mode deferral reads `Deferring WinRE Manager: Windows is not in a normal-running state`. The OS-fallback BitLocker deferral reads `OS-fallback deferred: C: could not be confirmed fully decrypted`. The strip stage runs between mount and injection; the source-ownership classification runs before the strip; the injection gate runs after the strip succeeded. A field engineer reading the log will see the difference immediately.

## The OS-fallback route deferred because C: is encrypted

**Symptom.** WinRE is registered on the OS partition, or an older run attempted to fall back to `C:\Recovery\WindowsRE`, while C: could not be confirmed fully decrypted. Earlier releases log `OS-fallback deferred: C: could not be confirmed fully decrypted`. A pre-existing `Enabled` result does not establish that an OS-hosted WIM remains available during recovery boot.

**Patch 5 policy.** An OS-hosted WIM is a layout-remediation condition for every ownership class. The manager first evaluates safe dedicated migration; C: encryption is not a blanket veto on that transition. A separate, unencrypted recovery partition is the supported arrangement for WinRE with BitLocker. The manager does not decrypt C: or change its protectors. [Microsoft WinRE guidance](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/windows-recovery-environment--windows-re--technical-reference?view=windows-11).

A last-resort OS route can be created only after actual dedicated creation failure, verified geometry, fully decrypted C:, and no acceptable previous or readable enabled route to retain. It is verified by actual location, expected bytes and saved fallback state, then reports warning and retains operation material. An encrypted C: never passes that fallback gate.

**Resolution.** Capture both conversion and protection status using `manage-bde -status C:` or `Get-BitLockerVolume`. Then read the dedicated-plan or pending-operation failure named in the log. Insufficient shrink capacity, unsupported geometry, indeterminate storage state, source-integrity failure and a failed registration switch need different remedies. Finishing encryption or suspending protection is not evidence that an OS-hosted recovery route is now dependable. Decrypting C: is not the default repair recommendation.

If a failure occurred after the active recovery partition was deleted, treat it as an interrupted recovery operation. Retain `pending-deployment.json`, its protected `pending.wim` and the resume task, and follow the [pending-deployment guidance](#a-pending-deployment-needs-review-v50-patch-5). Geometry restoration alone does not restore the deleted partition or its image. A fatal result means an acceptable route could not be verified; do not describe the machine as merely waiting on a healthy fallback.

The [recorded Hyper-V results](testing.md#recorded-hyper-v-validation) cover specific failures after deletion, with the OS volume encrypted and protection off. They do not establish successful use of a decrypted OS-fallback route.

## Target recovery partition could not be made unencrypted

**Symptom.** `Set-RecoveryPartitionReadyForWinRE` could not confirm that the target partition is ready and fully decrypted. The enable-only path records `LastEnableResult = "failed"`, increments its failure counter and returns warning 2. Pending deployment retains recovery material. Catch branches for a verified new route or a different registered image return fatal 3; the earlier pre-mutation source-change refusal returns warning 2. Other caught failures return warning 2 only when no geometry-restore failure is recorded and either the previous route is verified or the journal remains `Prepared`, otherwise fatal 3. It does not commit a new healthy deployment state; an earlier state file can remain or be invalidated according to recovery verification.

**Log signature (enable-only path).**

```
[ERROR] Enable-only path: target recovery partition could not be made unencrypted - deferring without further changes
[WARN] Re-run after the target volume is decrypted, or after the Device Encryption service has stabilised.
```

**Log signatures (pending deployment).** A target-readiness failure is wrapped by the pending-deployment catch:

```
[ERROR] Pending deployment stopped: Dedicated target could not be confirmed ready and fully decrypted.
```

The helper logs the specific cause first, for example:

```
[ERROR] Target partition <letter>: did not decrypt within <seconds>s (last state=<state>) - refusing to call reagentc /enable against an encrypted volume
[ERROR] Set-RecoveryPartitionReadyForWinRE: no drive letter available for target partition
[ERROR] Set-RecoveryPartitionReadyForWinRE: could not assign a drive letter to <disk>/<partition>
```

A failure while preparing a newly created partition can instead log `Could not make newly created recovery partition unencrypted - aborting recovery partition creation`. That branch removes the orphan where possible and returns creation failure; if no verified fallback can be established, the pending catch logs `Dedicated target creation failed; recovery material retained. No unverified OS-fallback switch was attempted.` after the `Pending deployment stopped:` prefix.

**Cause.** `Set-RecoveryPartitionReadyForWinRE` runs `manage-bde -off` against the target partition and polls `Test-VolumeEncrypted` at 5-second intervals up to a 300-second timeout. The failure means one of:

- The `manage-bde -off` call itself failed. The log line above the failure records the exact `manage-bde` output.
- The partition did not report confirmed-unencrypted within the 300-second timeout.
- A drive letter could not be assigned to the target partition, so the helper could not query it.
- `Get-Partition` could not find the target partition (rare; usually a transient `Storage` module issue).

**Resolution.** Investigate the target partition directly. From an elevated PowerShell, determine the target partition (the log line above the failure records the disk number and partition number), then:

```powershell
manage-bde -status <X>:
```

where `<X>` is the drive letter assigned to the target partition. Read the `Conversion Status:` line.

- **`Fully Decrypted`** — the partition is already clean. The helper's query may have hit a transient state; re-run `WinRE.ps1`.
- **`Fully Encrypted`, `Used Space Only Encrypted`, `Encryption In Progress`, `Encryption Paused`** — the partition is BitLocker-managed. Manually decrypt it:

  ```powershell
  manage-bde -off <X>:
  ```

  Wait for the status to report `Fully Decrypted`. Then re-run `WinRE.ps1`.
- **`The volume could not be opened by BitLocker`** — the partition is not managed by BitLocker. This is the expected state for a recovery partition. The helper's query may have hit a transient state; re-run `WinRE.ps1`.
- **`Decryption In Progress`, `Decryption Paused`** — wait for the decryption to finish, then re-run.

If the drive letter cannot be assigned (the helper logs `Set-RecoveryPartitionReadyForWinRE: could not assign a drive letter to X/Y`), free a drive letter: check `Get-PSDrive -PSProvider FileSystem` and `net use` for mapped drives that can be removed.

If a `manage-bde` call is being blocked (unusual, but antivirus and endpoint protection have been observed to do this), the log will show the `manage-bde` output. Resolve the block with the AV vendor's tooling, or add the recovery partition to the exclusion list, then re-run.

**When the counter reaches 3.** The enable-only path's failure increments `EnableFailureAttempts` in the state file. After three consecutive failures, the next run's loop-breaker fires (see "`reagentc /enable` keeps failing on the enable-only path" below).

## `reagentc /enable` fails with "cannot be enabled on a volume with BitLocker Drive Encryption enabled"

**Check where the image is registered.** Use `reagentc /info` and the harness's system diagnostic. The partition that must be usable is the one containing the recovery image.

- **Dedicated partition.** Check the last `Target partition` message, then follow [target decryption diagnostics](#target-recovery-partition-could-not-be-made-unencrypted). Device Encryption can race with preparation. A repeated failure on the [enable-only path](#reagentc-enable-keeps-failing-on-the-enable-only-path) has its own retry counter.
- **Image on C:.** Read `manage-bde -status C:`. `Protection Off` does not establish that the volume is fully decrypted. Investigate [migration to dedicated storage](#the-os-fallback-route-deferred-because-c-is-encrypted) instead of turning off OS encryption.
- **A pending deployment exists.** Inspect the [pending record](#a-pending-deployment-needs-review-v50-patch-5) and the reported failure before retrying. The enable-only counter does not describe a journalled deployment.

## `reagentc /enable` keeps failing on the enable-only path

**Symptom.** Two related cases share this section.

The first case — the enable-failure counter is building. The script deployed successfully on a prior run, the state file records the deployment as complete, and the enable-only path fires on every subsequent run because WinRE is still `Disabled`. Each run increments the counter, exits with `EXIT_WARNING`, and does not attempt a rebuild. The counter is visible in the log as `(attempt N of 3)`.

The second case — the loop-breaker has fired. The counter reached 3, and the next run exited with `EXIT_FATAL` without attempting anything.

### Case 1 — enable-only failure with the counter below the threshold

**Log signature.**

```
[INFO] Enable-only path: image current, WinRE disabled, on recovery partition
[INFO] reagentc /setreimage: exit=0, output=REAGENTC.EXE: Operation Successful.
[INFO] reagentc /enable (exit <n>): <output>
[WARN] reagentc /enable: exit=<n> -> hard failure
[WARN] Enable-only /enable failed (attempt 1 of 3). Not falling through to full update - the deployment is current and only the enable step failed, so a rebuild would not change the outcome. Will retry on next run.
```

Or, for the BitLocker-refusal variant:

```
[ERROR] reagentc /enable failed because the target volume is BitLocker-protected
[WARN] Enable-only /enable refused with the BitLocker error after the target partition was confirmed unencrypted (attempt 1 of 3). The Device Encryption service may have re-claimed the volume. Not falling through to full update.
```

Subsequent runs show `(attempt 2 of 3)` and `(attempt 3 of 3)`. Both variants increment the same counter.

**Cause.** `reagentc /enable` returned a terminal failure. The most likely causes:

- `ReAgent.xml` is corrupt or inconsistent. The registration path exists but the XML describes a location that no longer matches reality.
- The WIM at the reagentc-registered location is unusable. The `setreimage` call succeeded but the enable refused because the WIM could not be validated.
- A `Windows\System32\Recovery\` file is locked or ACL-denied.
- A `Windows\System32\Recovery\WinreAgent` component is in a bad state.
- Antivirus or endpoint protection is holding the recovery partition or the deployed `winre.wim` open.
- For the BitLocker variant: the target partition's recovery type GUID and attributes were not applied correctly, so the Device Encryption service re-claimed it before `/enable`. This is a configuration problem on the partition, not on the deployment.

**Resolution.** This is an "investigate the enable failure itself" case, not a "re-run the script" case. The deployment is already correct; nothing the script can do will change the outcome of the enable step.

1. Inspect the WIM at the reagentc-registered location:

   ```powershell
   reagentc /info
   ```

   Note the Location. Then verify a `winre.wim` exists there:

   ```powershell
   Get-Item "<location>\Recovery\WindowsRE\winre.wim"
   ```

2. Check `ReAgent.xml` for obvious corruption:

   ```powershell
   Get-Content "$env:windir\System32\Recovery\ReAgent.xml" -Raw
   ```

   A well-formed file has a `<WinreLocation>` element pointing at the registered location. A malformed or truncated file should be deleted (after `attrib -h -s -r`) and rebuilt. The production script's own `Invoke-ReAgentRegistrationRepair` function performs this recovery, but it only runs during the pipeline after a successful `reagentc /enable` returns `exit 0` with a mismatched status. If `reagentc /enable` is failing outright, the repair function is not reached.

3. Manually repair the registration from an elevated PowerShell:

   ```powershell
   attrib -h -s -r "$env:windir\System32\Recovery\ReAgent.xml"
   Remove-Item "$env:windir\System32\Recovery\ReAgent.xml" -Force
   reagentc /setreimage /path \\?\GLOBALROOT\device\harddisk<X>\partition<Y>\Recovery\WindowsRE
   reagentc /enable
   ```

   Replace `<X>` and `<Y>` with the disk and partition from the `reagentc /info` Location. If `/enable` succeeds, the underlying problem is resolved.

4. If `/enable` still fails, run `Get-WinEvent -LogName "Microsoft-Windows-WinRE-Agent/Operational"` for the corresponding entries. The WinRE-Agent operational log is the authoritative source for the specific reason `/enable` refused.

5. For the BitLocker variant: verify the target partition's type and attributes:

   ```powershell
   Get-Partition -DiskNumber <X> -PartitionNumber <Y> | Select-Object GptType, MbrType
   ```

   For GPT, the `GptType` should be `{de94bba4-06d1-4d40-a16a-bfd50179d6ac}`. For MBR, `MbrType` should be `0x27`. If the type is wrong, use `Set-RecoveryPartitionAttributes` (or `diskpart set id=...`) to fix it, then re-run the script.

6. If the enable now succeeds, delete the state file so the counter resets on the next run:

   ```powershell
   Remove-Item "$env:SystemDrive\Recovery\OEM\winre_state.json" -Force
   ```

   Then re-run `WinRE.ps1`. It will rebuild the WIM once (because the state file is absent) and complete normally.

If the enable never succeeds after the manual investigation above, the machine has an OS-level problem with WinRE that is outside this project's scope. File a bug with the operational log entries.

### Case 2 — the loop-breaker has fired

**Log signature.**

```
[ERROR] Refusing to retry reagentc /enable: it has failed on the last 3 consecutive runs and WinRE is still Disabled. Manual intervention is required.
[ERROR] Verify the machine has completed OOBE and is not in Audit Mode. To reset the failure counter, delete C:\Recovery\OEM\winre_state.json and re-run.
```

The run exits with code 3 (`EXIT_FATAL`).

**Cause.** The enable-failure counter reached 3 and the state file still records a non-`"ok"` `LastEnableResult` with WinRE `Disabled`. The loop-breaker fires to prevent the machine from silently cycling through the same failing path indefinitely.

The Audit Mode guard runs first, so on v43 patch 5 (further revision) this case cannot be caused by Audit Mode. The most likely causes are the same as Case 1, plus:

- The recovery partition is being held open by another process.
- The recovery partition itself has filesystem corruption.
- The WIM at the registered location is not a valid WinRE image (e.g. it was replaced by something else).
- For the BitLocker variant: the partition cannot hold the recovery type GUID (e.g. disk corruption in the partition table), so every recreation ends up auto-encrypted.

**Resolution.**

1. Follow the Case 1 investigation steps. Resolve the underlying cause.
2. Once `reagentc /enable` succeeds manually, delete the state file:

   ```powershell
   Remove-Item "$env:SystemDrive\Recovery\OEM\winre_state.json" -Force
   ```

3. Preview Repair before the next live attempt. Removing the ordinary state also discards deployment identity and can trigger a full update. Never reset a pending deployment by deleting recovery files.

**Under `-DryRun`** the loop-breaker logs `Would refuse to retry reagentc /enable: …` and continues, matching the pattern used by the Audit Mode guard. A dry run does not modify the state file or reset the counter.

## `reagentc /disable` fails at Step 5

**Read the surrounding lines.** The manager can disable WinRE before deleting its active partition or later when switching to a prepared target. The order depends on which partition holds the original image.

- **Before deletion**, look for `reagentc /disable failed (exit …)` or a failed confirmation that WinRE is disabled. The manager attempts to restore the prior route and resize target where applicable.
- **During a switch**, look for `Pending deployment stopped: WinRE disable failed`. A separate target may already contain the candidate. An active target may still hold the original image.

Check the exit code, `reagentc /info`, pending record and disk layout. A warning can accompany a verified previous route. If the prior route was lost or geometry restoration failed, treat the result as urgent. Do not delete `ReAgent.xml`, force a guessed registration path or remove recovery material. See [pending deployment recovery](#a-pending-deployment-needs-review-v50-patch-5).

## `dism /Export-Image` fails

**Symptom.** Step 4 of the full-update path.

**Log lines.**

```
dism /Export-Image failed with exit code <n>
```

or

```
dism /Export-Image reported success but <path> does not exist
```

**Cause.** DISM failure. Common causes: the source WIM is corrupt or incomplete, the destination volume is full, or the WIM has already been mounted by an interrupted run.

**Resolution.** Manual. The script exits with `EXIT_FATAL`.

1. Find the `Workspace selected:` line in the log and inspect that `<drive>:\Temp\WinREWork` for WIM size and integrity.
2. Check free space on the selected workspace volume. The script requires 3 GiB at admission, but a larger-than-expected source, OEM pack, or scratch peak can still exhaust it during servicing.
3. Check `Get-WindowsImage -Mounted` for stale mounts. If any mount's path is under the selected workspace, dismount it with `-Discard`.
4. Delete the selected workspace and its checkpoint file, then let the next run select a volume and start fresh.

## Base WIM download fails

**Symptom.** Step 2 of the full-update path, only reached when the source-selection chain falls through to the GitHub cold-start branch.

**Log lines.**

```
No active or fallback WinRE image found - forcing rebuild
Step 2: Obtaining base WIM
Base WIM source selection: neither registered nor hash-validated LKG usable; GitHub cold-start
7-Zip required
```

followed by a download error or a `FATAL` exit.

Under v47 the GitHub cold-start branch is the third tier of the source-selection chain. Reaching it means the registered image was not usable and the hash-validated LKG was either absent or failed its SHA256 validation. The source-selection line above the download tells you which branch was taken.

**Cause.** The GitHub repository hosting the base WIM is unreachable, the parts are missing, or 7-Zip is not installed and could not be installed via `winget`.

**Resolution.** Manual. The script exits with `EXIT_FATAL`.

1. Verify network access to `api.github.com` and the configured `$BaseWinRERepoApi` URL.
2. Verify 7-Zip is present at `C:\Program Files\7-Zip\7z.exe`. If not, install it via `winget install 7zip.7zip --scope machine` from an elevated shell.
3. Check the GitHub repository for the expected `winre.7z.NNN` parts. If the parts are missing, point the script at a mirror or restore the parts.
4. **Consider whether the source-selection chain is what you want.** A machine whose registered image was unusable but whose LKG is valid should not reach GitHub. If the log shows the GitHub cold-start branch but a copy of `C:\Recovery\WindowsRE\winre.wim` exists, check whether its SHA256 matches `state.CurrentImageHash`. If it does, the source-selection chain should have preferred it; a mismatch indicates the LKG was written under a different `DesiredStateId` — the LKG is deliberately not trusted in that case.

**Note (v44 patch 6).** Step 2 now removes any stale `winre.wim` before extraction and any stale `base.wim` before the rename. If a previous run was interrupted between extraction and rename, this cleanup closes the wedge on the next run. If you see a `Removing stale extracted WIM before extraction` or `Removing stale base.wim before rename` line in the log, the cleanup fired as designed.

## `New-Partition` fails after 3 attempts

**Symptom.** The OS partition has been shrunk and the eligible recovery partitions have been deleted, but the script cannot create the new partition.

**Log lines.**

```
New-Partition attempt 1 failed: ...
New-Partition attempt 2 failed: ...
New-Partition attempt 3 failed: ...
New-Partition failed after 3 attempts
```

**Cause.** The disk geometry changed between the read-only plan and creation, or a disk error prevented creation at the planned extent.

**Resolution.** The manager attempts to restore the resize target to its original size. That cannot recreate a deleted partition. A verified last-resort OS-fallback is possible only under [strict conditions](#the-os-fallback-route-deferred-because-c-is-encrypted) and returns warning **2**.

If the log shows `Pending deployment stopped: Dedicated target creation failed` after removal of the active partition, check the exit code and current registration immediately. An unresolved lost route or failed geometry restoration means fatal **3**. Preserve the candidate and journal. Follow [pending deployment recovery](#a-pending-deployment-needs-review-v50-patch-5) before retrying.

## The post-delete extension failed (v45 patch 1; bucket cap in v46 patch 2; ceiling-fill in v47 patch 2)

**Symptom.** The plan called for C: to grow into the space the old recovery partitions occupied (the surplus case). The extension ran after the deletions and failed after all retries. The script used its safe fallback and continued with a slightly different recovery partition layout than the plan intended — the recovery partition starts at the current (un-extended) C: end instead of the planned offset, and is sized to the plan's bucket rather than to the full remaining extent.

**Log signature.** The run continues past the extension failure:

```
[WARN] Post-delete extend attempt 1 failed: ...
[WARN] Post-delete extend attempt 2 failed: ...
[WARN] Post-delete extend attempt 3 failed: ...
[WARN] Post-delete C: extension failed after all retries; attempting the safe fallback (recovery partition at the current C: end) so WinRE remains deployable.
[INFO] Extension-failure fallback: creating recovery partition at <offset> MiB with size <size> MiB (fills the available extent up to the 2048 MiB managed-recovery ceiling; <trailing> MiB trailing unallocated extent will remain; the C: extension was not performed)
```

The run then proceeds to create, format, and deploy into the fallback partition. The exit code is 2 (`EXIT_WARNING`) because `$Script:nonFatalWarning` is set.

If the fallback also fails — the remaining extent after the current C: end is smaller than the plan's bucket size — the script restores C: to its original size and returns `$null`; the main flow falls through to the OS-fallback decision, and the log shows:

```
[ERROR] Extension-failure fallback unavailable: only <n> MiB free after the current C: end, less than the <m> MiB bucket. Falling through to the caller's OS-fallback decision.
```

**Cause.** `Invoke-OSPartitionExtend` runs three times with 5-second spacing between attempts. It fails when the storage stack refuses to grow C: into the freed space — typically because a file on the volume is unmovable, because a temporary lock is held by a system service, or because the disk has a physical constraint. The extension is a real operation on physical storage, and its failure is a storage-stack condition, not a script bug.

**Why the safe fallback exists.** Exact geometry — C: ending exactly at the planned boundary, recovery partition of exactly the planned size — is a goal, not a reason to leave WinRE disabled. When the extension fails, the script computes the largest recovery partition that fits between the current C: end and `AlignedManagedExtentEnd`. If that is at least the plan's bucket size, it creates the partition there, sized to `min(AvailableSize, 2 GiB)` — the full available extent, capped at the managed-recovery ceiling. This fills the extent in the common case, eliminating the trailing unallocated space; only when the surplus exceeds 2 GiB does a trailing extent remain. The alternative — restore C:, return `$null`, fall through to OS-fallback on an encrypted C: — leaves the machine degraded when a working dedicated recovery partition was one step away.

**Evolution of the fallback sizing rule.** Before v46 patch 2 the fallback assigned the entire remaining extent to the replacement partition, which on a layout with a large surplus could exceed the 2 GiB managed-recovery ceiling. v46 patch 2 introduced the ceiling but sized the partition to the plan's bucket — the smallest legal size — leaving the surplus as a trailing unallocated extent on every fallback. v47 patch 2 keeps the ceiling but fills up to it: the partition is sized to `min(AvailableSize, 2 GiB)`, which eliminates the trailing extent whenever the surplus fits under the ceiling.

**Resolution.**

1. **If the run continued past the extension failure** (the log shows `Extension-failure fallback: creating recovery partition`), nothing needs to be done. The machine is in a functional dedicated-recovery state; the trailing unallocated extent is intentional. The next full-update pass — triggered by a DSI change — will re-plan the layout from the plan's perspective.
2. **If the run did not continue** (the log shows `Extension-failure fallback unavailable`), the machine is on the OS-fallback route or has no working recovery route. Check the machine's end state with the harness Option 1. If a recovery route exists, no action needed. If neither route exists, follow the ["The machine has no recovery partition and WinRE is disabled"](#the-machine-has-no-recovery-partition-and-winre-is-disabled) section.
3. **If extension failures are recurring** on the same machine, the freed space after the old recovery partitions may be partially occupied by unmovable files or by a stale temporary allocation. Run `defrag C: /x` from an elevated shell and re-run.

## The non-OS sweep was suppressed (v50 patch 2)

**Symptom.** The run completes with its usual exit code (the sweep suppression does not change the exit code — it is observation-only), but the log shows that the non-OS-disk recovery-partition sweep in `Remove-StrayRecoveryPartitions` was suppressed. If a type-coded recovery partition on a secondary disk was expected to be removed and was not, this section explains why.

**Log signature.** One of the two suppression variants, followed by the usual `Stray-recovery cleanup summary` line:

[hypervisor detected]

```
[INFO] Test-RunningInVirtualMachine: signature '<sig>' matched (Manufacturer='<mfg>', Model='<mdl>') -> guest environment
[WARN] Stray-recovery cleanup: skipping the non-OS-disk sweep because a known hypervisor signature was detected. Any recovery partitions on non-OS disks are preserved. The OS-disk repair path is unaffected.
```

[detection indeterminate (fail closed)]

```
[WARN] Test-RunningInVirtualMachine: Manufacturer and Model are both unavailable - treating as indeterminate (fail closed)
[WARN] Stray-recovery cleanup: skipping the non-OS-disk sweep because detection was indeterminate (fail closed). Any recovery partitions on non-OS disks are preserved. The OS-disk repair path is unaffected.
```

Or, when the sweep does run (physical machine, no hypervisor signature) but preserves a mounted VHD/VHDX disk individually:

```
[WARN] Stray-recovery cleanup: preserving File Backed Virtual (mounted VHD/VHDX) disk <n> - a mounted virtual disk may contain another installation's recovery environment
```

On a clean physical machine whose sweep runs and finds nothing to preserve, the log shows the `Test-RunningInVirtualMachine: no known hypervisor signature (Manufacturer='<mfg>', Model='<mdl>') -> treating as physical` line, then the ordinary `Stray-recovery cleanup summary: no stray recovery partitions on non-OS disks` line.

**Cause.** The v50 patch 2 non-OS sweep suppression boundary addresses a specific hazard the sweep had on VM guests. `Get-Disk`'s `BusType` cannot distinguish a host physical disk exposed to a guest via passthrough (Hyper-V) or raw disk access (VirtualBox) from a genuine secondary internal disk. If the sweep ran inside such a guest, it could delete the host's own recovery partition. The boundary detects the guest environment via `Win32_ComputerSystem` Manufacturer/Model signatures and suppresses the entire sweep. Indeterminate detection (query failure, empty metadata) also suppresses — the fail-closed direction. A non-OS disk reported as `File Backed Virtual` (a mounted VHD/VHDX file) is preserved individually regardless of the hypervisor detection result, because a mounted virtual disk may contain another installation's recovery environment.

**This is expected behavior.** The suppression is a protective response, not a failure. It is the same shape as the [VMD-query-indeterminate deferral](#vmd-hardware-detection-was-indeterminate-v44-patch-6) and the [native-boot VHDX gate](#the-script-refused-to-run-because-the-os-volume-is-on-a-native-boot-vhdx-v49): a safety check whose query cannot complete is treated as unsafe rather than permitted to proceed.

**Resolution.**

- **Detected guest or uncertain VM detection.** The manager skips the non-OS deletion sweep. It can still work on the guest OS disk if the separate topology check permits it.
- **No recognised hypervisor signature.** The manager treats the machine as physical. Look for the cleanup summary. A `File Backed Virtual` disk is individually excluded, as are unsupported buses. The guest check is a heuristic. Avoid exposing physical disks to a guest during repair.
- **A partition you wanted to keep is listed for deletion.** Stop before live repair. Check the disk's identity, ownership and contents. Have an administrator protect or safely disconnect the secondary disk if appropriate. Never detach a running OS disk or its backing storage.

## Drive letters exhausted

**Symptom.** The script cannot assign a drive letter to the newly created recovery partition.

**Log signatures.** One or more of:

```
No drive letter available
```

```
Exhausted all candidate letters for disk <n> part <m>
```

```
Invoke-DriveLetterAssignment: target partition <n>/<m> no longer exists - aborting letter search
```

```
Invoke-DriveLetterAssignment: target disk <n> is <offline|status> - aborting letter search (bring the disk online and re-run)
```

```
All three methods failed for <letter>: - <diagnostic>
```

The last form is the per-letter diagnostic — the error from the last of the three assignment methods (`Set-Partition`, `Add-PartitionAccessPath`, `diskpart assign`). It names the specific reason each letter is being rejected, for example `diskpart: The specified drive letter is not free to be assigned` for a letter reserved by a mapped network drive.

**Cause.** Different root causes for different signatures:

- **`No drive letter available`** — `Get-AvailableDriveLetter` returned nothing because every letter from D: to Z: is already reserved. Reservations are checked against `Get-Volume`, the Mount Manager's DOS Devices registry key (which is where mapped network drives and `subst` reservations live), and a `Test-Path` fallback. A letter reserved by `net use` or `subst` is now correctly seen as in-use and skipped.
- **`Exhausted all candidate letters`** — the letter loop tried every candidate and none of the three assignment methods took. The `All three methods failed for <letter>: - <diagnostic>` line immediately above names the specific reason.
- **`target partition <n>/<m> no longer exists`** — the target partition was deleted mid-search. Rare; usually indicates a concurrent process removed it.
- **`target disk <n> is <offline|status>`** — the disk the target partition lives on has gone offline or is in a non-Online state. The function refuses to burn through every candidate letter against a target that cannot accept one.

**Resolution.** Manual. The script calls `Remove-OrphanPartition` on the new partition and returns `$null`. The main flow falls through to OS-fallback.

Before retrying:

1. **Free a drive letter.** Check `Get-PSDrive -PSProvider FileSystem` and `net use` for mapped drives that can be removed. A mapped `Z:` (or any mapped letter) is a common cause and is now correctly detected by the availability check.
2. **If the signature is the offline-disk bail-out**, bring the disk online and re-run: `Get-Disk -Number <n> | Set-Disk -IsOffline $false`.
3. **If the signature is `All three methods failed` with an unusual diagnostic**, investigate the target partition and its disk with `Get-Disk -Number <n> | Format-List` and `Get-Partition -DiskNumber <n>` before re-running. The diagnostic string names the specific failure.

## `Get-BitLockerVolume` returns null

**Symptom.** `Test-VolumeEncrypted` or `Set-RecoveryPartitionReadyForWinRE` falls back to parsing `manage-bde -status`.

**Log lines.** The fallback path is silent by default in production; the harness (`Test-WinRE.ps1`) logs it. Under production, if the target volume is queried and the fallback fires, the behaviour is transparent — the helper proceeds with `manage-bde` text parsing.

**Cause.** The BitLocker module is not loaded, the cmdlet failed, or the machine lacks the BitLocker feature. This is common on client SKUs where BitLocker is not enabled or on Windows Home.

**Resolution.** Automatic. The fallback path parses `manage-bde -status` output. The fallback is tightened: `Protection Off` alone is not sufficient evidence of safety. Only a confirmed `Conversion Status: Fully Decrypted` (or the `could not be opened by BitLocker` classification) makes the fallback return confirmed-unprotected; anything else returns unknown, and the helper's caller treats unknown as "not safe to proceed."

The refusal is deliberate: the script will not assume BitLocker is safe when it cannot confirm. The target partition is then deferred to the next run.

## `manage-bde -status` output cannot be parsed

**Symptom.** `Test-VolumeEncrypted` returns `$null` on a machine where BitLocker is clearly in one state or the other.

**Log lines.** The failure surfaces as an indeterminate result from `Test-VolumeEncrypted`. The first caller to observe it, `Set-RecoveryPartitionReadyForWinRE`, logs:

```
[WARN] Target partition X/Y (Z:) encryption state indeterminate - sleeping 5s and re-checking
```

and sleeps 5 seconds to give the BitLocker service a chance to report a clean state. If the re-check is still indeterminate, the helper proceeds to run `manage-bde -off` against the target anyway — a partition that might be encrypted is treated as if it is. The `manage-bde -off` output recorded in the log is where you diagnose the format change: on a clean partition it reports `ERROR: An error occurred (code 0x80070057): The parameter is incorrect`, and on an encrypted one it reports `Decryption is now in progress`.

**Cause.** A Windows build changed `manage-bde -status` output format. The regexes for `Protection On` / `Protection Off` / `Conversion Status:` no longer match.

**Resolution.** Manual.

1. Run `manage-bde -status C:` from an elevated shell and capture the output.
2. Run `scripts\Test-WinRE.ps1`, Option 1. The parser self-test checks 3 and 4 will FAIL, and the raw `manage-bde -status` output is dumped to the diagnostic. Compare the format to the regex in `Test-VolumeEncrypted`.
3. Update the regex in `scripts/WinRE.ps1` and mirror it in `scripts/Test-WinRE.ps1`.
4. File an issue with the raw output and the Windows build number.

## `reagentc /info` location regex fails

**Symptom.** The harness reports `[FAIL] reagentc location field is missing or invalid (WinRE is Enabled)` or a separate location-resolution failure. With WinRE disabled, an absent location can produce `SKIP`.

**What to check.** Run `reagentc /info` from an administrator terminal. Compare the reported folder with the harness result. The parser accepts supported drive-letter, GLOBALROOT and volume-GUID paths. Resolving the disk and partition is a separate check. An empty enabled location, stale registration or unavailable volume can all require investigation. See [location checks](#the-active-winre-route-could-not-be-resolved-to-a-partition-v46-patch-2). Include the redacted output and Windows build in a bug report if a legitimate path is rejected.

## The state file is missing or empty

Check `C:\Recovery\OEM\winre_state.json` and the latest log. A missing, unreadable or stale state normally prompts fresh evaluation when the manifest is available. Rebuilding may change the image and partition layout. A [pending deployment](#a-pending-deployment-needs-review-v50-patch-5) takes priority over ordinary state evaluation.

- A Restore that replaced the WIM invalidates ordinary state. An already-matching backup leaves it unchanged.
- An unverified geometry restoration can prevent a state write. Inspect the actual error and disk layout, even if a previous state file remains.
- A stale deployment identity can follow an OS, hardware or driver recipe change. Patch 5 alone does not change the identity recipe.
- If the file repeatedly disappears, check permissions and external cleanup jobs. Do not copy state from another computer.

See [state and idempotency](state-and-idempotency.md) and [offline recovery](#the-manifest-fetch-failed-and-the-machine-is-offline).

## The machine is in OS-fallback and stays there

**Symptom.** The active `winre.wim` is on C:, commonly under `C:\Recovery\WindowsRE`. The state may record `UsedOSFallback = true`.

In v50 patch 4 and earlier, matching state could keep this route on the fast path until a deployment-input change or manual reset. **Patch 5 changes that policy:** matching DSI and foreign acceptance do not make OS-fallback converged. The run assesses current dedicated capacity and safety conditions. A currently blocked attempt reports its actual reason and retains recovery material.

### OS-fallback, retrying the dedicated path

1. Read the current log and the diagnostic harness output. Identify the actual constraint; free space alone does not prove that `Resize-Partition` will succeed.
2. Resolve that constraint. Patch 5 reassesses capacity using actual requirements, without requiring a DSI change or waiting for a coarse free-space bucket to change.
3. Re-run Repair. An existing pending operation takes precedence and must validate its original candidate and current topology before resuming.
4. Inspect the final registered location, image-hash result, capacity and enable outcome. Registration checks do not replace a recovery-boot test.

Do not delete `pending-deployment.json` or its candidate to force a retry. Routine state/deferral-file deletion is no longer the first-line remedy for freed-space cases. For an older script, upgrade only after preserving the existing logs and recovery image; use the release-specific instructions below for historical failures.

### The v45 plan-rejection corner (fixed in v46 patch 1)

**Symptom.** Under v45 patch 1, the machine falls into OS-fallback on the full-update path and stays there. The state file records a matching `DesiredStateId`; subsequent scheduled runs accept the state and do not retry. The machine is stable but degraded — WinRE is registered on the OS partition rather than on a dedicated recovery partition.

**Log signature.** The v45 run that produced the OS-fallback state contains:

```
[INFO] Partition plan: recovery reclaim N MiB, contiguous free M MiB, shrink S MiB, extend E MiB, bucket B MiB, planned offset O MiB, alignment reserve 344 KiB
...
[INFO] Confirmed deletion of partition 4 on disk 0
...
[ERROR] Planned recovery extent is no longer free after deletion (offset=... size=... overlapCount=0); restoring OS partition (C:)
```

Two features distinguish this from other post-delete failures: the `alignment reserve 344 KiB` value in the plan summary line, and `overlapCount=0` in the post-delete check. Other post-delete failures produce different messages (`New-Partition` failure, `Format-Volume` failure, and so on) and are documented under their own sections above.

If C: is encrypted, the failure is followed by the compound OS-fallback deferral:

```
[WARN] OS-fallback deferred: C: could not be confirmed fully decrypted (Test-VolumeEncrypted=True). ...
```

If C: is fully decrypted, the run reaches OS-fallback successfully and logs `Operating mode: OS-FALLBACK (WinRE on OS partition...) - degraded but functional`.

**Cause.** This is the v45 plan-clamp bug fixed by v46 patch 1. On a machine whose factory layout places the last partition exactly 1 MiB past the disk-end reserve, `Get-PartitionPlan` computes `tailEnd` from that partition's offset without clamping to `diskSize - 1 MiB`. The aligned managed extent end (`floor(tailEnd / 1 MiB) × 1 MiB`) therefore lands 1 MiB past the reserve. The post-delete geometry check (`$plannedEnd -gt ($diskSizeNow - 1MB)`) correctly rejects the plan, but the plan it rejected is wrong in the first place.

The machine fell into OS-fallback with a state file that matched the failing `DesiredStateId`, so subsequent scheduled runs accepted the state and did not retry. The machine stayed in OS-fallback until an operator manually deleted the state file.

Field case: **Lenovo IdeaPad 3 15IAU7** (MT 82RK, Win 11 build 26200, GPT, Samsung SSD 980 500GB), 2026-10-02. This is the first v45 destructive-path failure on physical hardware, and the first time the post-delete geometry check fired outside a test harness.

**Resolution.** Update to v46 patch 1 or later. The clamp is applied before aligning `tailEnd`, on both the blocking-partition branch and the no-blocking-partition branch. The same factory layout now produces a valid plan; the post-delete geometry check passes with the partition end exactly 1 MiB inside the disk end.

`ScriptVersion` moves from 45 to 46, so the `DesiredStateId` changes and the machine performs one full-update pass on its next scheduled run. The OS-fallback state is cleared by the DSI mismatch automatically. On v46 patch 1 the machine reaches `DEDICATED` on the first full-update pass after the state file is invalidated.

Deleting the state file did not fix the underlying v45 geometry defect. Update to a supported release before retrying.

**If you see this on a v46 patch 1 or later build,** the plan-clamp fix is not the explanation. Check the log for the specific post-delete failure that produced the OS-fallback outcome — the plan-clamp symptom specifically shows `alignment reserve 344 KiB` in the plan summary and `overlapCount=0` in the post-delete check. Any other combination points at a different cause; see the compound-signature discussion in [The OS-fallback route deferred because C: is encrypted](#the-os-fallback-route-deferred-because-c-is-encrypted) or [The machine has no recovery partition and WinRE is disabled](#the-machine-has-no-recovery-partition-and-winre-is-disabled).

## The machine keeps rebuilding and never takes the fast path (label-only recovery partition)

A volume labelled `Recovery` or `WINRE` may be a data partition. Its name alone cannot authorise reuse or deletion. In the harness choose **1** and look under **Recovery partitions**. A row with `isTyped=False` and `isLabel=True` has a matching label only.

If the active location is on that partition, the manager seeks a properly typed recovery partition on the OS disk. Check the plan and warning details. A blocked shrink is a deferral and does not by itself justify fallback. An existing [OS-fallback](#the-machine-is-in-os-fallback-and-stays-there) also needs a dedicated layout.

Do not delete, relabel or change a partition type to force the fast path. If the problem recurs, collect the partition inventory, `reagentc /info` and a redacted log for [review](#reporting-a-bug).

## VMD hardware present but no driver matches

**Symptom.** A machine with a VMD controller (Intel 12th gen and later typically) does not get VMD drivers injected.

**Log lines.**

```
VMD hardware present: True (N matching device(s) out of M pattern(s))
Required drivers (VMD): 0
```

or

```
Skipping <name>: CPU gen <n> outside <min>-<max>  (harness `Test-VmdDrivers` line; production logs `Skipping <name>: no matching VMD hardware detected` instead)
```

**Cause.** The manifest's `cpuGenMin` / `cpuGenMax` does not cover the machine's Intel generation, or the machine's CPU generation could not be parsed.

**Resolution.** Investigate the CPU generation.

1. Check `(Get-CimInstance Win32_Processor).Name` for the raw CPU string.
2. Check `Get-IntelProcessorGeneration -CPUName $cpu` in a PowerShell session. If it returns `$null`, the CPU-generation regex does not match this CPU's name.
3. If the regex is at fault, update `Get-IntelProcessorGeneration` in both `scripts/WinRE.ps1` and `scripts/Test-WinRE.ps1`. The two are mirrored on purpose; update both.
4. If the CPU generation is correct but the manifest does not cover it, update the manifest.

The harness (Option 9, VMD drivers) also logs a warning with the raw CPU string when an Intel CPU is detected but its generation cannot be parsed, which makes this failure mode visible. As of v18, the harness also records a `SKIP` result (not a PASS) in that case, because driver applicability was not evaluated.

**Related.** As of v49, a candidate that resolves to a VMD package whose INFs do not match the machine's actual controllers is refused by the pre-deployment storage-applicability gate. See "The pre-deployment storage-applicability gate refused the candidate" above.

## Reporting a bug

See [CONTRIBUTING.md](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/CONTRIBUTING.md). Redact usernames, machine names, serial numbers and private paths. Never post recovery keys, passwords or credentials. Use [private security reporting](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/SECURITY.md) for a suspected vulnerability. Include the following details when relevant.

- `WinRE.ps1` version.
- Windows build.
- Vendor, model, Lenovo machine type.
- Partition style (GPT or MBR).
- BitLocker state — **both** `Protection Status:` and `Conversion Status:` from `manage-bde -status C:`. The `Conversion Status` value matters: on the OS-fallback route, `Fully Encrypted` with `Protection Off` is one of the states that the script defers on, and on the dedicated-partition route, the target partition's conversion status is what determines whether `Set-RecoveryPartitionReadyForWinRE` will need to run `manage-bde -off`. Omitting the conversion status makes the report impossible to diagnose.
- The target recovery partition's BitLocker state — the `manage-bde -status` output for the partition reagentc is registered to. The harness's `Test-WinRE.ps1` Option 1 reports this automatically.
- `ImageState` from `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Setup\State` if the machine may be in Audit Mode or OOBE.
- Free space on C: and the total size of C: if the run exited with a pre-shrink deferral. The v45 patch 1 free-space check refuses to shrink C: below a 3 GiB reserve, and the deferral reason names the projected post-shrink free space.
- Whether a deferral marker file exists at `C:\Recovery\OEM\winre_partition_deferred.json`. If it does, its contents (the `DesiredStateId` and `Since` fields) tell you the exact DSI under which the destructive sequence deferred.
- Exit code.
- If the run exited with code 2 and the log shows `Another WinRE Manager instance is already running (program lock file is exclusively held)`, note whether any other `WinRE.ps1` process (scheduled task, manual invocation, RMM tool, Intune remediation) was running at the same time. As of v44 patch 4, this is not a failure — the other instance is doing the work — but the reporter should confirm they are not looking at a machine with a scheduled task stuck in a running state. Check the scheduled task's "Last Run Result" via `Get-ScheduledTaskInfo`.
- If the run exited with code 2 and the log shows `VMD hardware detection was indeterminate; deferring because the driver set cannot be safely determined`, include the raw PnP enumeration error from the line above it (`VMD hardware detection reported N error(s) during PnP enumeration: …`). The specific error text is what distinguishes a service issue from an antivirus/EDR block from a device in an error state.
- If the run exited with code 2 and the log shows `Offline fallback: the machine requires a full update (state file is stale or unhealthy), but the driver manifest is unavailable` or `Offline fallback: using state file's stored DesiredStateId`, note whether the machine was actually offline (no network, DNS failure, proxy) and what the state file's `LastUpdated` timestamp is. This discriminates the offline-fallback deferral (machine unchanged, next scheduled run with network completes the work) from the fast-path-under-offline case (degraded-success, exit 2). Under v47, also include the state file's `DeployedWinREMetadata` value if present — a missing anchor forces `$needInject = $true` and produces Case 2 rather than Case 1.
- If `Decision` shows `DEFERRED` or `RETRY BACKOFF`, include `Why`, the reported resize target, its free and total space and any retry time.
- **If the run exited with code 2 and the log shows the v47 patch 1 race detector firing** (`Registered-source recheck at <site> : CHANGED` followed by `Registered WinRE source changed during candidate preparation`), include the captured fingerprint line (`Captured registered-source fingerprint: location=…, version=…, hash=…`), the recheck line, and the change triple (`location=<bool> version=<bool> hash=<bool>`). Also note whether any Windows Update activity was in flight at the time. The exact change pattern is useful field data: the race detector has not fired in the field yet.
- **If the run exited with code 2 and the log shows the v47 patch 1 strip stage failing** (`Strip: initial Get-WindowsDriver enumeration failed`, `Strip: re-enumeration failed`, `Strip: enumeration entry has no Driver field`, `Strip: Remove-WindowsDriver failed`, or `Strip: exhausted iteration budget`), include the exact failure line, the pre-strip inventory log lines (`Strip:   <OEM#.inf> | <provider> | <version> | <orig>`), and the number of packages in the pre-strip inventory. Also include the source-selection line that named the branch the run took, since a machine whose registered image carries non-Microsoft drivers is the case the strip stage exists for. This path has not been exercised in the field.
- **If the run took the full-update path on a machine that should have been on the fast path, and the log shows `State has no DeployedWinREMetadata anchor`, `Registered WinRE metadata changed from … to …`, or `Registered WinRE metadata could not be read`**, include the state file's `DeployedWinREMetadata` value, the currently-registered WinRE's `Version` and `SPBuild` (from `reagentc /info` and `Get-WindowsImage` on the registered WIM), and the log lines named in "The rebuild ran because the registered WinRE metadata changed" above. The rebuild-because-of-a-changed-anchor and rebuild-because-of-an-unreadable-image branches have not been exercised in the field.
- **If the log shows `Pre-injection third-party driver count: N` with N > 0 after the strip stage**, include the pre-strip inventory lines from the strip stage and the exact pre-injection count. The strip stage uses the filterless form of `Get-WindowsDriver`, which Microsoft documents as the third-party inventory of a mounted image; the pre-injection count uses the legacy filtered form retained for injection-delta accounting. A disagreement between the two is a real signal about how DISM reports the image, and the project wants field data on when it fires.
- If the run exited with code 2 and the log shows `Extension-failure fallback: creating recovery partition` or `Extension-failure fallback unavailable`, this is a v45 patch 1 / v46 patch 2 post-delete extension failure. Include the machine's disk layout from `Test-WinRE.ps1` Option 1, the plan's bucket size, the trailing unallocated extent size (if the fallback fired), and the current C: end and disk end.
- After deletion or a failed partition transition, include the last confirmed stage, exit code, current WinRE status and location, partition count, OS volume encryption state and whether a pending record and candidate remain.
- If the manager could not acquire the program lock, include the relevant error and concurrent processes or scheduled tasks.
- If the log contains `CmdletizationQuery_NotFound_DiskNumber` or `No MSFT_Partition objects found with property 'DiskNumber'`, note the disk number the error names and whether the machine has a card reader or an empty USB enclosure attached. As of v46 patch 2 (production) and v22 (harness), the guard silences the error; include the exact text and the version banner so the reporter can confirm the fix applies.
- If the log shows `Planned recovery extent is no longer free after deletion (offset=... size=... overlapCount=0)` following the deletion of the old recovery partition, and the plan summary line shows an `alignment reserve` value, this is the v45 plan-rejection corner fixed by v46 patch 1. Include the version banner from the top of the log (v45 patch 1 or later), the `alignment reserve` value, and the state file's `DesiredStateId` at the time of the failure. See [The v45 plan-rejection corner](#the-v45-plan-rejection-corner-fixed-in-v46-patch-1).
- If the run exited with code 3 and the log ends with `FATAL: WinRE Manager requires an elevated (Administrator) PowerShell session.`, this is **expected behavior**, not a bug. The v48 patch 2 elevation guard refuses unelevated launches in milliseconds. The fix is to relaunch from an elevated prompt or via `scripts\WinRE-Manager.cmd`. No bug report is needed.
- **If the log shows the v50 patch 2 non-OS sweep suppression** (`Stray-recovery cleanup: skipping the non-OS-disk sweep because a known hypervisor signature was detected` or `... because detection was indeterminate (fail closed)`), this is **expected behavior**, not a bug. The suppression is the safe direction on a guest whose non-OS disks may include a passthrough host disk. Include the `Test-RunningInVirtualMachine:` verdict line above the suppression line and the output of `Get-CimInstance Win32_ComputerSystem | Select-Object Manufacturer, Model`. If the machine is a physical machine that should not have matched any hypervisor signature, the Manufacturer/Model strings are the diagnostic. The `File Backed Virtual` per-disk preservation (`Stray-recovery cleanup: preserving File Backed Virtual (mounted VHD/VHDX) disk <n>`) is likewise expected when a VHD/VHDX is mounted on a non-OS disk.
- If the run exited with code 2 and the log shows `Unsupported OS architecture '<arch>'`, this is the v48 patch 1 architecture gate refusing to run on a non-x64 host. Include `[Environment]::Is64BitOperatingSystem`, `$env:PROCESSOR_ARCHITECTURE`, `$env:PROCESSOR_ARCHITEW6432`, and the output of `Get-CimInstance Win32_OperatingSystem | Select-Object OSArchitecture, Caption, BuildNumber`.
- If the run exited with code 2 and the log shows `Dedicated recovery partition plan rejected: anchor is ...` or `intervening anchor is N MiB smaller than the plan requires`, this is a v48 intervening-anchor rejection. Include the anchor partition's current size, filesystem, type code, BitLocker state, and drive letter, plus the full partition inventory from `Get-Partition -DiskNumber <n>`.
- If the run exited with code 2 and the log shows `recovery-typed partitions exist beyond the intervening anchor's recovery cluster`, this is the v48 multi-intervening rejection. Include the full partition layout from `Get-Partition -DiskNumber <n>`.
- If the run exited with code 2 and the log shows `Offline fallback: stored LocalInputsId <hash> does not match the current locally-computable inputs <hash>`, this is the v48 offline hardware-drift guard. Include both hashes and the state file's `LastUpdated`.
- If the run exited with code 3 and the log shows `Preserving existing target ... as rollback copy` followed by `copy failed - restoring rollback copy` or `rollback restore hash verification failed`, this is the v48 transactional WIM replacement's failure branch. Include the source path, target path, source hash, and the rollback-hash verification outcome. This branch has not been exercised in the field and the project wants field data on it.
- The relevant slice of the log — not the whole file unless asked.
- The output of `Test-WinRE.ps1` Option 1, which reports what the production script would see on this machine and includes the BitLocker, Windows Setup state, target-partition state, and classifier verdicts. If the report is about the fast path or the state file, also include the output of Option S. The Option 1 output also includes the "Storage controllers" block for the v49 applicability gate.

### v49-specific bug data

The v49 features and their log lines are catalogued in the feature-specific sections above. Include the exact strings as they appear in your log, plus the surrounding context the individual section asks for.

- **The source-ownership classification.** Include the source path, the classification decision (one of `Manager-Owned`, `Manager-Lineage`, `Foreign-No-Drivers`, `Foreign-With-Drivers`), and whether the machine was expected to be stripped-and-reinjected on that run. In particular, a `Foreign-With-Drivers` source that the operator did not expect — a registered WinRE that the manager itself deployed — is high-signal.
- **The never-downgrade storage-driver check.** Include the driver's INF name, its version, the version already present in the mounted image, and the source of the candidate driver (OEM pack, VMD package, or manifest). A check that skipped a driver the operator believes is genuinely newer is a bug.
- **The pre-deployment storage-applicability gate.** Include the candidate image path, the machine's SCSIAdapter-class devices (from the harness Option 1 "Storage controllers" block, harness v28), and the manifest version. This gate has never fired in the field; a field log of the refusal is high-signal.
- **The native-boot VHDX fail-closed gate.** Include the volume inventory from `Get-Volume` and the output of `Get-Disk` for the OS disk. Report whether the machine is a native-boot VHDX and whether the operator expected the manager to support that topology.
- **The backup action.** Include the source WIM path, the destination directory, the source hash, the copy hash, and the `backup.json` contents. Include whether the destination directory pre-existed and its free space.
- **The restore action.** Include the backup directory path, the `backup.json` contents, the resolved current route, and whether the transaction completed or restored the rollback copy. Include the log lines for the three mid-transformation failure paths if any fired.
- **The temporary resume task.** If the task is present after a run, include the invocation context (interactive vs SYSTEM, `$PSCommandPath` populated vs null), which interruption occurred (Ctrl+C, hard kill, reboot, or an exception in the outer catch), whether the task was left registered, and — if the resume run subsequently completed the operation — the log from the resume run. The Ctrl+C trigger is the load-bearing one; it was verified end-to-end on the ASUS PRIME H510M-D (2026-10-09). The other interruption classes — the outer catch, the three `Invoke-RestoreAction` mid-transformation failure paths (WIM-deployment failure, `/setreimage` failure, `/enable` failure), a hard kill, and a reboot mid-run — have not been exercised in the field.
- **The stable install location.** Include the source path, the installed path, the source hash, the installed hash, and whether the task was registered against the installed copy. If the install step refused because the copy hash did not match, include the two hashes and the AV/EDR product name if one is in use.

### v50 patch 5 specific bug data

Include the observed registered route, dedicated partition size/free space, preservation/managed disposition, expected-versus-observed image-hash result, and the first precise error. If a pending record exists, include its schema version, phase and relevant logged verification outcome; redact sensitive paths. Preserve the record and candidate. State clearly whether the result came from an isolated regression, personal-machine run, disposable VM or actual recovery boot. Existing v50.4 success logs are baseline evidence, not validation of patch 5.

### v50 patch 4 specific bug data

The v50 patch 4 release adds five new failure-mode signatures. Include the exact strings as they appear in your log, plus the surrounding context the individual section asks for.

- **An indeterminate WinRE-status refusal (historically the Step 5 guard).** Include the current summary `Why:` field or `Pending deployment stopped:` line, raw `reagentc /info` output, OS UI language, exit code, pending record and resume-task presence. The recorded hardware/VM runs do not establish these branches.
- **The resume-script staging warn-only parent chain.** Include the exact WARN line and the ACL of the parent directory from `Get-Acl -Path '<anc>' | Format-List Owner, AccessToString`. The warning is expected on machines with an imperfect parent ACL; the ACL is what distinguishes "expected" from "unexpected on this machine".
- **The resume-script staging directory safe-clear refusal.** Include the exact refusal line, the output of `Get-ChildItem C:\Recovery\OEM\Resume -Force`, and the staging directory's attributes from `Get-Item C:\Recovery\OEM\Resume -Force | Format-List Name, Attributes`.
- **The resume-task staging lifecycle flags FATAL exit.** Include the exact FATAL line, the task's state from `Get-ScheduledTask -TaskName 'WinRE Manager - Resume'`, and the staging directory contents. This branch has not been exercised in the field.
- **The internal-bus scoping on the non-OS sweep.** This is a behavior change, not a new log signature. If a type-coded recovery partition under 2 GiB on a USB, SD/MMC, iSCSI, Fibre Channel, or unknown-bus disk was expected to be deleted and was preserved, include the `preserved unsupported-bus: disk <n> (bus=<bus>)` line from the sweep's summary and the disk's `BusType` from `Get-Disk -Number <n> | Format-List BusType, FriendlyName`. The preservation is the intended behavior — the sweep and the workspace selector now share the same internal-bus allowlist.

## Related documents

- [exit-codes.md](exit-codes.md) — what each exit code means.
- [architecture.md](architecture.md) — where each failure mode fits in the pipeline.
- [testing.md](testing.md) — how to use the harness to diagnose, including the v45 destructive-path regression test plan and the v47 patch 1 destructive-adjacent coverage gaps.
- [deployment.md](deployment.md) — the "One instance per machine" precondition for manual invocations and the offline behavior of the scheduled task.
- [state-and-idempotency.md](state-and-idempotency.md) — the deferral marker's relationship to the deployment identity and the operator reset procedure.
- [recovery-partition.md](recovery-partition.md) — the full partition lifecycle, including the v45 patch 1 and v46 patch 2 pre-shrink deferral reasons, and the v47 patch 1 race detector.
