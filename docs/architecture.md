---
title: "How WinRE Manager repairs Windows RE | Architecture"
description: "How WinRE Manager selects, services and relocates Windows Recovery Environment, protects recovery images, and resumes interrupted deployments."
---

# Architecture

`WinRE.ps1` owns the repair decisions. The menu in `WinRE-Manager.cmd` launches Repair, Backup, Restore and the diagnostic harness. It also manages scheduled maintenance, backup cleanup and update checks. Three separate builders produce the OEM driver maps.

[Get started](https://github.com/ArthurJDurand/WinRE-Manager#just-want-to-fix-winre-on-your-pc) · [Follow the pipeline](#the-pipeline) · [Inspect the state files](#the-state-carrying-artifacts) · [Review the safety rules](#the-four-design-invariants) · [Check the evidence](testing.md#v50-patch-5-validation)

## What problem it solves

Repair aims to register and enable the right `winre.wim` on one adequately sized, unencrypted, recovery-type partition on the Windows disk. Three separate checks matter.

- **Can Windows find the image?** A clone, disk migration or manual registration can leave a stale path. An image on C: needs a dedicated target even if `reagentc /info` says `Enabled`. [Microsoft recommends separate storage for WinRE](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/windows-recovery-environment--windows-re--technical-reference?view=windows-11#hard-drive-partitions) so that recovery remains available when Windows is encrypted.
- **Can the partition hold and service it?** A replacement image can outgrow its partition. The manager checks both total space and usable free space. It also checks encryption on the target volume. `ProtectionStatus=Off` can coexist with `VolumeStatus=EncryptionInProgress`.
- **Can recovery see the Windows disk?** Some controllers need additional drivers, including Intel VMD drivers on certain PCs. A firmware setting can change which drivers are needed. An INF match is useful evidence, but only a recovery boot can test access to the disk.

Repair also checks Windows setup state. If the computer is still being prepared, finish setup before attempting a live repair. See [the setup guard](#the-pipeline) and [field failures](#a-note-on-the-field-failures).

## Safe layout repair and interrupted deployment (v50 patch 5)

Image ownership and recovery placement answer different questions. A foreign image can require relocation without authorizing any change to its bytes. A current manager-owned image can require a larger partition without needing another rebuild. Patch 5 assesses the actual registered layout and the existing-partition capacity rule before ordinary fast-path, enable-only and pending-reboot exits.

Both unchanged-image relocation and deployment of a newly serviced image use the pending-deployment workflow. Before partition mutation, the selected bytes are copied to the protected `%ProgramData%\OEM\WinRE-Manager\PendingDeployment\pending.wim`, independently hash-verified, and bound to a trusted record at `%ProgramData%\OEM\WinRE-Manager\pending-deployment.json`. The record pins that candidate path and expected source hash; its modes are `Managed` and `Preserved`. These are deployment dispositions, not additional ownership classes.

The persisted phases are `Prepared`, `MutationStarted`, `Copied`, `Registered` and `Verified`. They describe what has been recorded, not instructions to replay old partition numbers. A resumed Repair validates current topology and expected bytes before proceeding. Pending recovery is loaded before ordinary dispatch and cleanup, then resumed after the hardware/topology gates and before network or DSI-dependent preparation. A DSI change does not make an unfinished operation disposable.

Where the active route lies outside the deletion set, the manager can prepare the dedicated target and copy and verify the image before disabling the previous registration. Replacing the active partition itself leaves a window in which **WinRE can be unavailable**. The independent image and journal allow a retry. They cannot recreate the deleted partition or guarantee a successful retry.

Active-route identity must be resolved before preparing or copying to a selected target. Drive-letter, GLOBALROOT and volume-GUID locations retain the registered folder; comparison requires the same partition and normalized folder, so two folders on one partition are not interchangeable. An unresolved enabled route cannot be treated as an independent target merely because partition resolution returned no result. When reagentc reports `Enabled` without a location, the reader leaves the route unresolved rather than substituting a possibly stale registry value. Disabled-state registry fallback remains available.

Successful retirement requires verification of the actual registered target, expected WIM hash, partition suitability and saved state. An unreadable, untrusted or malformed record stops the run. An unresolved operation retains the protected candidate and journal. Automatic retry depends on a usable task and staged script. See [state and idempotency](state-and-idempotency.md#pending-deployment-record-v50-patch-5) and [validation](testing.md#v50-patch-5-validation).

OS-fallback remains constrained to cases where the dedicated path cannot currently complete safely. An encrypted C: does not veto a safe transition to a separate unencrypted recovery partition, and the manager does not decrypt C:. An encrypted OS-fallback route is never an accepted healthy endpoint. `Enabled` and matching bytes are registration/integrity observations; a successful WinRE boot requires a boot test.

**Last-resort fallback.** `Deferred` stops the current attempt without invoking fallback. When dedicated creation fails, `Invoke-LastResortOSFallback` refuses if geometry restoration failed, C: is not confirmed fully decrypted, or an enabled route can be retained. An indeterminate status or unresolvable enabled location also stops fallback. The helper verifies the copied bytes, enabled OS route and persisted state before reporting a degraded result.

A verified fallback returns warning 2 and reports `OS-FALLBACK` / `DEGRADED FALLBACK`. The journal stays in `Registered` and the protected candidate remains. The manager requests retention of the resume task and attempts to write a one-hour execution delay. Only a verified dedicated commit retires the pending operation.

## The pipeline

[![After checking for pending work, Repair can keep, enable, move or rebuild an image. An unresolved check requires review.](assets/repair-paths.svg)](assets/repair-paths.svg)

The order matters because a previous run may have left a verified image ready to deploy.

1. **Check access and serialize live runs.** Initialize the summary, require elevation even for `-DryRun`, start logging and open `%ProgramData%\OEM\Logs\WinREManager.lock` with `FileShare.None`. A lock I/O exception returns warning 2. Other lock setup failures stop live Repair and Restore, but Backup may continue. DryRun skips the lock.
2. **Inspect the pending journal.** An invalid record stops the run. A valid pending operation blocks Backup and Restore with warning 2. Without pending work, Backup runs here, before the setup guard.
3. **Check Windows setup.** Live Repair and Restore return warning 2 for a nonempty `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Setup\State\ImageState` value other than `IMAGE_STATE_COMPLETE`. A missing or unreadable value does not trigger this guard. DryRun logs the deferral and continues. This is a manager policy. Microsoft documents [special handling for Audit Mode and Sysprep](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/reagentc-command-line-options?view=windows-11#enable). The manager does not use `/auditmode`. The observed `0x4c7` was a field result, not a universal Windows response.
4. **Prepare for interruption.** Live runs attempt to stage the script and register the temporary SYSTEM task. If unsafe staging leaves a possibly unsafe task in place, stop. Restore dispatches here. The task always invokes Repair, even after interrupted Restore.
5. **Check Repair eligibility.** Read hardware identity, require x64, run the [native-boot VHDX check](#native-boot-vhdx-fail-closed-gate), then compute `LocalInputsId`. These gates apply to Repair, including preview. A VM whose virtual disk is backed by a VHDX file can still qualify.
6. **Resume pending work first.** If a journal exists, `Invoke-PendingWinREDeployment` handles it and returns. Live Repair validates the protected image and current route. DryRun reports the pending work. Neither path needs a fresh driver manifest, a new `DesiredStateId` or ordinary workspace cleanup.
7. **Otherwise, resolve the current inputs.** Fetch the manifest, resolve the OEM pack, detect VMD, select required drivers and compute `DesiredStateId`. An unavailable manifest leads to the [offline guard](#offline-guard).
8. **Check the live route.** First, ordinary Repair attempts to remove drive letters from `Recovery` or `WINRE` volumes **on the OS disk only**. It excludes boot and system partitions and skips volumes where `\Windows` exists or its absence cannot be established. DryRun only reports this cleanup. Then read WinRE status and saved state. An indeterminate status stops Repair before servicing.

Repair assesses the registered image and layout before the pending-reboot and enable-only shortcuts. A matching accepted foreign image or verified current managed image can go straight to unchanged-image relocation when the dedicated layout is inadequate. Other cases may require servicing or a safe refusal.

### Fast path (idempotent)

Entered when WinRE is enabled, the deployment inputs and image checks pass, and exactly one type-coded recovery partition on the OS disk holds the active image and meets the established reuse requirements. A recorded foreign acceptance permits unchanged bytes; it does not waive partition capacity or grant manager ownership. A suitable preserved image reports `PRESERVED-DEDICATED`.

The fast path skips WIM servicing, OS-disk resizing and registration changes. **A live fast path can still delete eligible recovery partitions on other internal disks.** It also clears the partition deferral marker and can reset stale counters. See [the sweep limits](#control-flow-invariants). A preview does not perform these deletions.

The same layout requirements apply during offline fallback. A successful offline check still reports `EXIT_WARNING` because the manifest could not be fetched; see [state and idempotency](state-and-idempotency.md#offline-fallback-trust-v44-patch-5) for the local-input and metadata checks and their limits.

### Enable-only path

Entered when WinRE is disabled, the current WIM is already correct, and the active dedicated partition passes the reuse requirements. Layout remediation takes precedence when the image is on C: or the dedicated partition is inadequate.

`Set-RecoveryPartitionReadyForWinRE` rechecks the dedicated target. If it cannot confirm decryption, the manager records a failed attempt, removes the checkpoint and returns warning 2. Otherwise it registers the observed folder with `reagentc /setreimage`. A registration failure falls through to the deployment path. Successful registration leads to `reagentc /enable`.

- **`"ok"`** — enable succeeded, no reboot required. Exit `EXIT_SUCCESS` (or `EXIT_WARNING` if a non-fatal warning was set).
- **`"reboot"`** — enablement needs a restart. Save `PendingReboot = true` and exit with `EXIT_REBOOT_REQUIRED` (code 1).
- **`"failed"`** — generic hard failure. Increment the state file's `EnableFailureAttempts` counter, write `LastEnableResult = "failed"`, remove the checkpoint file, and exit `EXIT_WARNING` (code 2). **The enable-only path deliberately does not fall through to full update on this outcome.** The deployment is already current; a rebuild would not change the outcome of the enable step. The next run will retry enable-only. After three consecutive failures the loop-breaker fires (see below).
- **`"bitlocker"`** — the enable attempt reported a BitLocker refusal. Increment the counter, record `LastEnableResult = "bitlocker"`, remove the checkpoint and exit with warning 2. The loop-breaker counts this alongside `"failed"`.

### Full-update path

Examples include a missing WIM, stale deployment inputs, an unreadable servicing metadata anchor or a route requiring repair without a verified copy-only source. The manager selects and classifies a source before deciding whether to service it. A source with third-party drivers and no manager ownership evidence follows the preservation path.

Both preserved and serviced candidates use the [pending-deployment workflow](#safe-layout-repair-and-interrupted-deployment-v50-patch-5). Completion checks the registered image, layout and persisted state. A required reboot during this operation can leave the journal in `Registered`. That journal takes priority over the separate `PendingReboot` flag below.

### Pending-reboot path

This branch requires a suitable dedicated layout, `PendingReboot = true` and a matching `DesiredStateId`. If WinRE is already enabled, ordinary evaluation continues. Otherwise the manager resolves the **current registered partition and folder**. Stored partition numbers cannot redirect the repair.

A target-preparation failure returns warning 2 without incrementing either counter. Successful enablement clears the pending flag and repair counter. An unsuccessful attempt leaves the flag set, records `RepairAttempts` and returns reboot required (1). After three recorded attempts, another unresolved run stops with fatal 3.

### Loop-breaker

With a suitable layout, the manager stops before another enable-only attempt if WinRE remains disabled, `EnableFailureAttempts` is at least three and `LastEnableResult` is `failed` or `bitlocker`. Live Repair removes the checkpoint, preserves the state file and returns fatal 3. Resolve the underlying problem before resetting the counter.

Under `-DryRun` the loop-breaker logs `Would refuse to retry …` and continues, matching the pattern used by the Audit Mode guard.

### Offline guard

When the manifest fetch fails after its retry budget, the script engages the **offline fallback** (v44 patch 5). It reads the state file's stored `DesiredStateId`, sets `$Script:offlineFallback = $true`, and skips the OEM pack resolution, the VMD detection, and the required-driver resolution, because all three depend on the manifest.

A first deployment requires a live manifest. Missing, unreadable or incomplete state without a usable `DesiredStateId` causes fatal 3. A stored `LocalInputsId` mismatch defers with warning 2. Older state without this field logs a warning and continues without that comparison.

The offline guard stops **new image servicing**. Local checks, pending-reboot handling, enable-only repair, unchanged-image relocation and the scoped non-OS sweep can still run before that stop. A successful offline fast path returns warning 2. Pending deployment recovery is separate and runs before the fetch.

### VMD fail-closed guard (v44 patch 6)

When the manifest is available, the script determines VMD hardware presence by enumerating present PnP devices that match the union of the manifest's `requiredDevices` patterns. As of v44 patch 6 the enumeration is fail-closed: if `Get-PnpDevice` reports an error during the query, the run treats VMD presence as **indeterminate** rather than as absent.

Guessing that VMD is absent risks omitting a necessary storage driver. On an indeterminate result, live Repair logs the error, removes the servicing checkpoint and returns warning 2 before WinRE registration or partition changes.

Under `-DryRun` the check logs the enumeration error and continues; the exit is not predicted. See [troubleshooting.md](troubleshooting.md) for the resolution.

## The eight steps

The servicing path. A layout-only repair can use the same deployment machinery without performing Steps 1–4; a pending operation is handled before normal scratch cleanup.

**Scope note (v50 patch 5).** The step numbers below describe the logical pipeline. The ordinary servicing path logs Steps 2 through 4; copy-only and preserved paths can skip these stages. The common deployment flow then reports preparation, native-tool results, verification and cleanup without the former Step 5/6/7 numbered headers. Its durable phases are Prepared, MutationStarted, Copied, Registered and Verified. Use the actual phase and operation evidence when reading a log rather than assuming that a numbered heading proves a transition completed.

**Step 1 — Wipe WorkDir.**
Delete `<WorkDir>\mount` and `<WorkDir>\base.wim` under the workspace selected in this run. Checkpoint as `Step=1`.

**Step 2 — Obtain base WIM.**
With a local image available, `Select-BaseWinRESource` compares the registered image with a hash-validated last-known-good (LKG) copy. An older or unusable registered image, or an indeterminate comparison, favors a valid LKG. Copy the selected WIM to `WorkDir\base.wim` and compare the copy's SHA256 with the source. If local selection fails, or initial discovery finds no image, the cold-start path downloads a base WIM. Record Step 2.

As of v44 patch 6, the GitHub download path removes any stale `winre.wim` at `$WorkDir\winre.wim` before invoking 7-Zip, verifies that 7-Zip produced `winre.wim` after extraction, and removes any stale `base.wim` at `$WorkDir\base.wim` before the `Rename-Item` call. Before patch 6, an interrupted previous run could leave a `base.wim` in place at the moment the next run reached the rename; the rename would fail and the machine would not progress past Step 2 until an operator deleted `WorkDir` by hand.

**Step 3 — Mount, classify source, strip, inject, dismount.**
Mount `base.wim` with `Mount-WindowsImage`.

**Classify the source's ownership class (v49).** Every candidate source WIM is classified into one of four ownership classes before the strip stage runs: `Manager-Owned`, `Manager-Lineage`, `Foreign-No-Drivers`, or `Foreign-With-Drivers`. The classification decides whether the strip-and-reinject pipeline applies. A `Foreign-With-Drivers` source is **preserved as-is**: the strip stage is skipped and the current recipe is not injected. The other three classes proceed through the strip and injection as in v47/v48. The classification gate narrows the v47 strip-everything policy to sources the manager itself deployed or in-box images with no third-party drivers; see "The v49 pipeline refinements" below for the full rationale.

**Strip every third-party driver (v47; skipped when the source classified as `Foreign-With-Drivers` in v49).** `Remove-AllThirdPartyDrivers` enumerates the mounted image with `Get-WindowsDriver -Path $MountDir` (no `-All`, no provider filter), removes each published `OEM#.inf` one at a time with `Remove-WindowsDriver`, and re-enumerates after every removal because the published numbering can change as packages are removed. The loop terminates only when a fresh enumeration returns zero entries. Every failure mode rejects the candidate: enumeration failure, removal failure, a missing `Driver` field on an enumeration entry, or budget exhaustion. Enumeration failure is never interpreted as zero drivers. On rejection the caller dismounts with `-Discard`, rolls the checkpoint back to Step 2, removes `base.wim` and any stale `winre_optimized.wim`, and exits `EXIT_WARNING` — no injection, no export, no partition replacement or registration change. The pre-strip inventory is logged as one line per package (published INF name, provider, version, original filename) for field evidence.

The manager downloads a resolved URL-based OEM pack before mounting. When servicing proceeds, it extracts the pack and injects the drivers with `Add-WindowsDriver`. It also downloads, extracts and injects required VMD packages. After injection, a detected storage driver downgrade causes the manager to discard the edits and preserve the original image. See [driver checks](driver-injection.md).

Lenovo OEM pack resolution distinguishes five states as of v44 patch 6: `unknown-mt`, `map-unavailable`, `no-entry`, `malformed-entry`, and `resolved`. `unknown-mt` and `no-entry` are legitimate "no pack available for this machine" answers and let the run proceed with `OEMPACK=NONE`. `map-unavailable` and `malformed-entry` mark the run with `$Script:ImageInjectionComplete = $false`.

**Storage applicability.** After injection and the downgrade check, Step 3 rejects a candidate that fails the [controller checks](#pre-deployment-storage-applicability-gate). The manager discards the mount, resets the checkpoint to Step 2 and returns warning 2 before partition replacement or WinRE disablement.

Once injection is confirmed complete (`$Script:ImageInjectionComplete = $true`), run `dism /image:<MountDir> /cleanup-image /StartComponentCleanup /ResetBase` on the mounted image. ResetBase removes superseded components from the WinSxS store inside the image; the size reduction it represents does not appear in the `.wim` file on disk until the image is re-exported in Step 4. ResetBase failure is non-fatal.

Dismount with `-Save` to commit the strip, the injected drivers, and the ResetBase changes on a serviced candidate. Preserved candidates use `-Discard` and the unchanged-image path instead. Checkpoint as `Step=3` **only if** `$Script:ImageInjectionComplete` is `$true`; the Step 3 checkpoint is bound to the source-content hash (v47 patch 2), so a later resume can prove the staged artifact was built from the source the current selection rules would choose. After this block, if `$Script:ImageInjectionComplete` is `$false`, the pipeline exits with `EXIT_WARNING` before Step 4 (the v44 patch 1 pipeline gate), and the abort branch removes both `winre_optimized.wim` and `base.wim` from `WorkDir`.

**Step 4 — Optimize.**
`dism /Export-Image /Compress:max` to `winre_optimized.wim`. This is where the ResetBase savings from Step 3 are materialised on disk as a smaller file. The exit code is checked; a non-zero exit is fatal. Checkpoint as `Step=4` **only if** `$Script:ImageInjectionComplete` is `$true`. The v47 checkpoint additionally records the source-content hash that produced this WIM (from Step 2, or recovered from `base.wim` when this execution resumed at Step 3), so a later resume can prove the staged WIM was prepared from a source that is still available with the same bytes.

**Step 5 — Ensure a suitable recovery partition.**

The selected deployment bytes are first protected by the pending-deployment workflow above. `Find-SuitableRecoveryPartition` reuses only one type-coded OS-disk recovery partition whose total size, measured effective free space and 2048 MiB ceiling meet the established reuse rule. The creation bucket is a separate rule; see [sizing policy](recovery-partition.md#two-thresholds).

If no candidate passes, `Ensure-AdequateRecoveryPartition` uses the read-only planner and shrink-first sequence. `-ExpectedSourceHash` binds the protected source to the accepted bytes. The source must reside outside the deletion set. `-PrepareBeforeDisable` allows an independent target to be prepared while the active route remains enabled. If the active partition must go, the manager attempts to disable WinRE before deletion and verifies the result. A failure can leave WinRE unavailable.

The existing single-intervening-anchor support, plan limits and 2 GiB protection remain. Patch 5 introduces no rightmost-data-partition or disk-tail placement policy. Geometry restoration alone cannot recreate a deleted partition or restore its WIM. The post-deletion failure release gate remains documented in [Testing](testing.md#the-post-deletion-failure-test-gating).

**Step 6 — Deploy and verify the WIM.**

Prepare the dedicated target as unencrypted. When the target is independent of the enabled route, copy and verify the image before switching registration. `Deploy-WimTransactional` attempts file-level rollback on failure. The protected pending candidate remains separate from that rollback copy.

Register the chosen target and attempt enablement. Verify the observed registered location, expected image hash, dedicated layout and available servicing space before declaring completion. Managed and preserved state writes remain distinct: acceptance of a foreign WIM does not populate `CurrentImageHash`. Persist and read back the state before retiring the pending record and releasing its source.

The pending executor can return success (0), reboot required (1), warning (2) or fatal (3). A failed state write after successful registration leaves the verified route in place. The [exit-code reference](exit-codes.md) distinguishes refusal before mutation, loss of a previous route and failure to persist the new one.

**Step 7 — Retire pending work and clean up.**

After verifying the new route and reading back state, a managed deployment attempts to refresh the LKG. Preserved images skip that refresh. The manager removes the journal before releasing the protected image. Cleanup failures after retirement can produce a warning. The subsequent `Remove-StrayRecoveryPartitions` sweep can delete recovery-type partitions up to 2 GiB on eligible non-OS disks. It skips detected or indeterminate VM environments, file-backed disks and buses outside the allowlist. A volume label alone cannot authorize deletion.

**Step 8 — Report the outcome.**

The common executor reports `DEDICATED` or `PRESERVED-DEDICATED` after the verification in Step 6. A verified last-resort `OS-FALLBACK` remains pending and bypasses successful retirement. The outer `finally` block attempts temporary drive-letter cleanup and applies the resume-task retention policy. Verification of registration does not test boot.

## The state-carrying artifacts

| Artifact | Path | Purpose | Lifetime |
|---|---|---|---|
| **State file** | `C:\Recovery\OEM\winre_state.json` | Records the deployment identity and its observed companions. Identity fields: `DesiredStateId`, `CurrentImageHash`, `InjectedDriverSetVersion`, `DeployedWinREMetadata` (v47), `LocalInputsId` (v48 patch 1). Route and target fields: `DeployedDiskNumber`, `DeployedPartitionNumber`, `UsedOSFallback`, `PendingReboot`. Runtime counters: `LastEnableResult`, `EnableFailureAttempts`, `RepairAttempts`. Metadata: `LastUpdated` (write timestamp, used by the offline-fallback log line). v49 additions: `ForeignSourceAcceptedHash` (records accepted unchanged source bytes, including preservation after a detected downgrade) and `LineageId` (the persistent lineage identifier written into the provenance marker). | Persists across runs. |
| **Checkpoint file** | `C:\ProgramData\OEM\Logs\winre_checkpoint.txt` | Records servicing progress. Steps 3 and 4 can bind a staged image to its source hash. | Can survive a deferral or interruption. Cleared after verified deployment. |
| **Log file** | `C:\ProgramData\OEM\Logs\WinRE-Manager.log` | Append-only event log. | Rotated by the operator, not by the script. |
| **Program lock file** | `C:\ProgramData\OEM\Logs\WinREManager.lock` | Exclusive-handle target for the single-instance guarantee (v44 patch 4). | Persists across runs; the file's existence is not the lock, the open handle is. |
| **Partition deferral marker** | `C:\Recovery\OEM\winre_partition_deferred.json` | Records reason/category and bounded execution backoff; capacity is freshly assessed (patch 5). | Separate from the pending-operation owner; an obsolete marker can be cleared without discarding the protected candidate. |
| **Pending deployment** | `%ProgramData%\OEM\WinRE-Manager\pending-deployment.json`, with `%ProgramData%\OEM\WinRE-Manager\PendingDeployment\pending.wim`. | Binds the selected deployment disposition, expected bytes and protected candidate to an unfinished operation; handled before ordinary DSI/checkpoint cleanup. | Retained until the actual route and persisted state are verified; not cleared by DSI mismatch. |
| **WorkDir** | Selected from eligible fixed NTFS volumes and recorded in the checkpoint. | Scratch space for mounts, downloads and intermediate WIMs. | Cleanup is attempted after journal retirement, before the stray-partition sweep. |
| **Backup sidecar** | Operator-supplied `<backup-dir>\<timestamp>\backup.json`, alongside the same directory's `winre.wim` copy. Each `-Action Backup` run creates a new timestamped subdirectory (`yyyy-MM-dd_HHmmss`). | Records the captured WIM's source hash, size, and DISM servicing metadata, for a future `-Action Restore`. | Persists in the operator's backup directory; not touched by the repair pipeline. |
| **Manager config file** | `C:\ProgramData\OEM\WinRE-Manager\manager.json` | Stores the [backup-root catalogue](#the-manager-config-ownership-gate). | Written when a trusted settings path is available. |

The [state reference](state-and-idempotency.md) describes the file schemas. Inside a serviced image, `Sources\Recovery\WinRE-Manager\provenance.json` can carry `LineageId` so a later run recognizes manager lineage.

## The idempotency key

`DesiredStateId` is a SHA256 over a deterministic set of inputs:

```
HW=<Manufacturer>|<Model>|<MachineType>
OS=<Build>
CPU=<vendor>|<generation or N>
VMD=<True|False>
MANIFEST=<manifest.version>
OEMPACK=<resolved OEM pack version or NONE>
SCRIPT=<ScriptVersion>
```

A changed input invalidates the ordinary deployment state and triggers reassessment. Source classification can still require preservation. Even a matching ID cannot waive image or layout checks. Patch 5 retains `ScriptVersion=50`. The patch level is excluded.

The `CPU` and `VMD` inputs were added in v44 patch 1. They capture the two hardware inputs that determine VMD driver selection, which the v43 ID did not cover. The `CPU` field is `vendor|generation`, with the literal string `N` when the generation cannot be parsed (AMD, Intel Celeron/Pentium/Atom/Xeon, N/J-series). The `VMD` field is `True` or `False` (the .NET Boolean string form of the machine-wide presence check), computed from the union of manifest `requiredDevices` matched against present PnP devices.

The design deliberately excludes things that change frequently but should not trigger a rebuild: the current date, the current WIM hash at the registered location (that's a separate check), and the machine's serial number. As of v47 the WIM hash is also no longer a rebuild trigger at all — the drift detector compares servicing metadata (`Version` + `SPBuild`) instead. The WIM hash remains in use for copy verification, deployment verification, LKG validation, and the pre-`/disable` race detector, but it does not enter the `DesiredStateId` and does not force a rebuild on its own. The `DeployedWinREMetadata` field plays the drift-detection role.

`LastEnableResult` and `EnableFailureAttempts` are *not* part of the `DesiredStateId` — they are runtime counters that affect the control-flow decision, not the identity of the deployment. A machine with a non-zero counter is still "the current deployment" as far as the state-file comparison is concerned; the counter tracks the *enable* step's history, not the *deploy* step's identity.

`DeployedWinREMetadata` (v47) is also *not* part of the `DesiredStateId`. It records what the last successful deployment actually produced, so the next run's drift detector has a baseline to compare the currently-registered image against. It is an *observed* value, not a *desired* input; the same reasoning that keeps the WIM hash out of `DesiredStateId` applies to it.

The deferral marker (v45 patch 1) is also *not* part of the `DesiredStateId`. Its `DesiredStateId` field records the DSI under which the deferral was written, but the marker's presence does not change the DSI.

**The v49 pipeline refinements are not DSI inputs.** The source-ownership classification, the never-downgrade check, and the storage-applicability gate are parts of the WIM production recipe — what the script *does* to a base image and how it decides whether the candidate is deployable — not deployment inputs. The v49 `ScriptVersion` bump from 48 to 49 is what converges the fleet on the new pipeline; future recipe refinements that do not bump `ScriptVersion` would not change the DSI, and a machine whose inputs do not otherwise change would keep its earlier-recipe WIM until a natural DSI change triggered its next rebuild.

### LocalInputsId (v48 patch 1)

`LocalInputsId` is a separate hash from `DesiredStateId`, computed over a strict subset of the DSI inputs:

```
HW=<Manufacturer>|<Model>|<MachineType>
OS=<Build>
CPU=<vendor>|<generation or N>
```

The local hash excludes `VMD`, `MANIFEST`, `OEMPACK` and `SCRIPT`. A firmware-only VMD change can escape offline comparison because detection uses manifest patterns. A changed script version is also outside this local check.

The [offline guard](#offline-guard) compares the local hash against stored state when available. The pending executor also compares it with the journal. If local inputs changed, it reruns storage applicability on a read-only mount. Preserved candidates receive that check even when the local hash matches.

## The four design invariants

Every decision in WinRE Manager is subordinate to four rules, in this order.

1. **Never break Windows RE.**
2. **Never leave a machine without a working recovery route** — to the extent the machine, its OS, and its storage stack allow.
3. **Minimize the `reagentc /disable` → `reagentc /enable` window.**
4. **Do no work unless needed. When work is needed, prepare everything before touching anything.**

These rules guide implementation and review. They cannot guarantee uninterrupted recovery. [The Hyper-V failure tests](testing.md#recorded-hyper-v-validation) show the interval after deletion when WinRE was unavailable, and the subsequent retries that restored it.

### Rule 1 — never break Windows RE

The checks below reduce the risk of damage. A valid plan cannot guarantee that Windows will complete each operation.

| Safeguard | Enforced by |
|---|---|
| Replacement requires a valid layout plan. | `Get-PartitionPlan` rejection — the plan's refusal conditions, all logged with a reason. |
| A volume label alone never authorizes deletion or reuse. | Type-code gate in the delete loop, in `Find-SuitableRecoveryPartition`, and in `Remove-StrayRecoveryPartitions`. |
| An active partition in the deletion set is ordered last. | Delete ordering in `Ensure-AdequateRecoveryPartition`. |
| An unresolved enabled route blocks replacement. | v46 patch 2 pre-deletion resolver guard. |
| The layout assertion fails closed if the OS partition cannot be resolved for the adjacency check. | v46 patch 2 fail-closed branch in `Assert-RecoveryPartitionLayout`. |
| Recovery-typed partitions over 2 GiB are never deleted or reused. | Ceiling enforced in the plan, in `Find-SuitableRecoveryPartition`, and in `Remove-StrayRecoveryPartitions`. |
| The extension-failure fallback never creates a partition larger than the 2 GiB managed-recovery ceiling. | v47 patch 2 ceiling-fill in the fallback branch: `min(AvailableSize, 2 GiB)`. |
| Failed transitions attempt to restore the resize target and expose incomplete restoration. | `Restore-OSPartitionSize` and `$Script:GeometryRestoreFailed`; size restoration is not a deleted-partition rollback. |
| Incomplete injection blocks a serviced deployment. | Step 3 checks `$Script:ImageInjectionComplete` before export. |
| Injection starts from a clean third-party driver inventory. | The strip stage must verify zero remaining drivers. Foreign sources with drivers bypass both stripping and injection. |
| New partitions receive recovery type codes at creation. | Recovery type code applied at `New-Partition` time. |
| Dedicated targets require a confirmed unencrypted volume. | `Set-RecoveryPartitionReadyForWinRE` checks the target during preparation. |
| Live Repair and Restore require exclusive ownership. | The program lock uses `FileShare.None`. |
| An intervening-anchor layout is validated before the anchor is touched. | v48 anchor validation: on the OS disk, not C:, not a recovery-typed partition, not EFI/MSR/system/reserved, NTFS, accessible for resize, sufficiently large, shrinkable from the right, with no unexpected intervening geometry. |
| An existing target WIM has a rollback path. | `Deploy-WimTransactional` verifies a rollback copy before replacement and attempts restoration on failure. |
| An unelevated launch stops before the lock, hardware probes and manifest fetch. | The elevation guard can still write logs. |
| Repair supports x64 only. | The architecture check returns warning 2 after dispatching standalone actions. |
| Default Repair refuses a file-backed virtual OS disk with another nonvirtual disk, or an indeterminate topology. | v49 native-boot gate; warning before Repair partition/WinRE changes. Backup and Restore dispatch earlier. |
| Serviced candidates must pass the controller check. | Step 3 compares the mounted image's INF entries with the enumerated hardware IDs. |
| A detected storage driver downgrade blocks deployment of the edited image. | The post-injection check discards the edits and starts preservation of the original bytes. |
| Interrupted work has a retry path. | The pending record protects Repair material. A registered temporary task can invoke Repair after an interruption. |
| Selected safety checks require positive evidence. | See [the fail-closed checks](#the-fail-closed-principle-v49-patch-2). |
| The non-OS-disk recovery-partition sweep is suppressed under a detected or indeterminate hypervisor, and mounted VHD/VHDX disks are preserved individually. | v50 patch 2 `Test-RunningInVirtualMachine` gate at the top of `Remove-StrayRecoveryPartitions`, plus the per-disk `File Backed Virtual` preservation inside the sweep's disk loop. |

The v50 patch 3 additions to Rule 1 enforcement — the post-deletion verification on the non-OS sweep, the empty-parts guard in `Get-GitHubBaseWinRE`, the fail-closed drive-letter normalization, the fail-closed workspace enumeration, and the volume-root preservation in `Add-ManagerBackupRoot` — are listed under the Control-flow invariants below. The table above is not extended because those additions are refinements to existing gates rather than new gates.

### Rule 2 — never leave a machine without a working recovery route

**A retained image is not a bootable recovery route.** After deletion, a failure can leave WinRE disabled until a later Repair succeeds. The [recorded tests](testing.md#recorded-hyper-v-validation) reproduced that interval after creation and formatting failures and after a forced process stop. A restored partition size cannot recover deleted contents.

| Failure or interruption | What the manager can do |
|---|---|
| Pre-shrink fails | Stop before disabling WinRE or deleting a partition. Attempt to restore the resize target if needed. |
| Deletion fails | Attempt size restoration and previous-route restoration separately. An already deleted recovery partition cannot be re-registered in place. |
| Dedicated creation fails | Check the [last-resort fallback conditions](#safe-layout-repair-and-interrupted-deployment-v50-patch-5). C: must be fully decrypted and no usable enabled route can be retained. |
| Geometry remains unverified | Refuse to commit a verified deployment. Keep pending material for investigation. |
| WIM replacement fails | Attempt to recover the previous file from a verified rollback copy. That attempt can fail. |
| Repair or Restore is interrupted | A registered resume task can start **Repair**. It does not replay the Restore command. Check the [task and staged script](#temporary-crash-recovery-scheduled-task) before relying on automatic recovery. |

**Intervening partition.** One validated data partition between Windows and Recovery can serve as the resize target. Multiple intervening partitions and a surplus requiring anchor extension defer. The 2026-10-06 field run established the successful single-anchor case. The adjacent GPT failure tests do not establish how an intervening anchor behaves after deletion.

**The Restore residual.** A failed WIM copy attempts to restore and verify the previous bytes; rollback can itself fail. Later `/setreimage` or `/enable` failures occur after the replacement WIM is in place and do not undo that copy. Unresolved paths preserve the resume task when available so a later Repair can reassess the route; the task is a recovery attempt, not a completion guarantee. These failure paths have not been exercised in the field.

### Rule 3 — minimize the `reagentc /disable` → `reagentc /enable` window

The timing depends on the location of the enabled image. On the dedicated Repair path, prepare the deployment image and journal first. Perform any required pre-shrink before disabling WinRE. Then choose the sequence that fits the observed layout.

| Target | What must happen while WinRE is disabled |
|---|---|
| Independent of the active route | The manager can create or reuse the target, copy the WIM and verify its hash **before** disabling the old route. The switch still requires rechecking the destination, registering and enabling it. |
| Same partition as the enabled route | Disable and verify first, then replace and verify the target WIM, register and enable it. |
| Replacement of the active recovery partition | Disable before deletion. Deletion, any required extension, creation, formatting, target preparation, copying and registration can all occur while recovery is unavailable. |

An already disabled route needs no further disable command. An interruption during the switch can leave the machine without an enabled route. The protected candidate and journal support a later retry.

### Rule 4 — do no work unless needed; prepare everything before touching anything

- **Healthy dedicated layout.** Skip image servicing and OS-disk resizing. Check for eligible stray recovery partitions on other disks.
- **Current image, registration disabled.** Try enable-only repair when the dedicated layout qualifies.
- **Current or preserved image, inadequate layout.** Use unchanged bytes where the source can be verified. Layout repair may still require partition replacement.
- **Image servicing required.** Select and classify the source. For a serviceable source, prove the third-party driver inventory is empty before injection. Check the result for storage driver downgrade and applicability before export.

Repair protects the selected bytes before attempting the dedicated transition. Planning and pre-shrink checks reduce the risk of failure after deletion. They cannot eliminate it.

## The v47 rebuild pipeline

The v47 release changes the way a rebuild selects and prepares its seed image. It does not change the four design invariants, the four control-flow paths, or the eight-step pipeline shape; it changes what happens inside Step 2 (source selection) and Step 3 (image servicing), and it adds a pre-`/disable` recheck that runs before whichever `reagentc /disable` an execution reaches first.

The change was driven by an architectural problem in the pre-v47 design. Every rebuild seeded from the currently-registered WinRE image, so rebuild N depended on rebuild N−1 and third-party drivers injected by prior runs accumulated silently inside the registered image. The deployment identity (`DesiredStateId`) remained a fingerprint of the *inputs* that produced the image, but the image's *contents* drifted as a function of the machine's rebuild history. Two consequences followed: the fleet could not be externally proven to hold a normalized driver set, and a machine that had been rebuilt many times carried more driver packages than a freshly-provisioned one under the same recipe.

The v47 servicing recipe strips third-party drivers, rechecks the inventory and injects the current driver set. Later versions added [ownership checks](#source-ownership-classification) to decide which sources may be serviced.

### Source selection

Step 2 now selects the base WIM from one of three sources, in preference order:

1. **The currently-registered WinRE image.** The default source when its servicing metadata (`Version`, `SPBuild`, `SPLevel`, with `Architecture` required to match) is at least as new as the manager's last-known-good copy.
2. **The manager's last-known-good copy.** `Get-LKGWinREImagePath` looks for a WIM matching the saved manager hash at `C:\Recovery\WindowsRE\winre.wim` or on a recovery-type OS-disk partition. A valid LKG wins if the registered image is older, unusable or cannot be compared reliably.
3. **The GitHub base-WIM repository.** Step 2 uses the download path if initial discovery finds no image or the local selector returns no usable source.

The comparison considers `Version`, `SPBuild` and `SPLevel` with matching architecture. This allows a known newer local copy to protect against rebuilding from an older registered image.

The LKG is trusted only when its SHA256 matches state.CurrentImageHash. In patch 5, a verified dedicated deployment persists and reads back the ownership state before attempting a transactional refresh of the manager-owned LKG. A failed refresh produces a warning without undoing the good dedicated route. Any stale or damaged fallback whose hash differs from the saved manager-owned hash is not promoted. Preserved foreign bytes never refresh the manager-owned LKG.

Loose discovery can trigger local selection. A discovered WIM still needs to qualify through its registered location or its manager-owned hash.

### The last-known-good copy

`Get-LKGWinREImagePath` returns a `@{ Path; Hash }` pair when the LKG is valid, `$null` otherwise. The validity test has two parts:

- The file exists at one of the discovery locations and is readable.
- Its SHA256 matches `state.CurrentImageHash`.

**v48 patch 1 added LKG-by-hash at any discovered recovery location.** When the canonical path is missing or its hash does not match, the helper scans every type-coded recovery partition on the OS disk for a `winre.wim` whose SHA256 matches `state.CurrentImageHash`. The canonical path remains preferred when its hash is valid; the discovery scan runs only when it is not. A discovered WIM whose hash matches is accepted as LKG — provenance is content, not pathname. Discovery may assign temporary drive letters to recovery partitions; those letters are added to `$Script:tempDriveLetters` and cleaned up at end of run under the existing temp-drive-letter cleanup.

The second condition is what makes the copy "known good". A stale file, a partially-written file from a crashed prior run, or a file that has been tampered with all fail the equality and are not promoted. The helper logs a WARN on each failure so a fleet-wide hash mismatch is visible in the logs.

### The strip stage

Step 3 inserts a strip between mount and injection, subject to the v49 source-ownership classification described in the next section. `Remove-AllThirdPartyDrivers` takes the mounted image and removes every third-party driver from it:

- Enumerate with `Get-WindowsDriver -Path $MountDir`. No `-All`. No provider filter. This is the form Microsoft documents as the third-party inventory of a mounted image.
- For each published `OEM#.inf`, call `Remove-WindowsDriver -Path $MountDir -Driver <published name>`.
- Re-enumerate after every removal, because the published numbering can change as packages are removed (removing `oem5.inf` may renumber `oem7.inf` to `oem5.inf`, and so on). The loop terminates only when a fresh enumeration returns zero entries.

The strip is a **hard gate**, not a best-effort operation. Every failure mode rejects the candidate:

| Failure | Result |
|---|---|
| Initial enumeration fails | Candidate rejected. |
| Re-enumeration fails at any iteration | Candidate rejected. |
| Enumeration entry is missing its published INF name | Candidate rejected. |
| `Remove-WindowsDriver` fails for any entry | Candidate rejected. |
| Iteration budget exhausted without reaching zero | Candidate rejected. |
| Final enumeration returns a non-zero count | Candidate rejected. |

On strip failure the caller discards the mount, resets the checkpoint to Step 2, removes `base.wim` and any stale optimized WIM, and returns warning 2 before injection, export or partition replacement. A preserved source bypasses the strip stage.

The pre-strip inventory is logged as one line per third-party package, with the published INF name, provider, version, and original filename. This is diagnostic: it records what the source image contained before the strip, and over time the fleet logs answer whether Microsoft's WU servicing ever delivers a WinRE image with third-party driver packages already present.

### Why the strip is Rule 4's enforcement, not a separate rule

When servicing is authorized, proving that the strip reached zero prevents stale third-party packages from accumulating across rebuilds. A failed strip rejects the edited candidate before changing the active registration. The [preservation branch](#source-ownership-classification) takes a different route and keeps the original bytes.

### The pre-`/disable` race detector

Windows Update may service the registered WIM while Repair prepares another image. `Get-RegisteredWinREFingerprint` records the observed location, version and SHA256 when available. An unreadable registered WIM and an absent enabled route are distinct observations. If an unreadable WIM becomes readable, or a new enabled route appears, Repair must reassess.

Patch 5 checks for change around protected staging, during target preparation and before switching an enabled route. A failed recheck after pre-shrink can trigger an attempt to restore the resize target. An unresolved journal and its protected image remain available for investigation. The [exit-code guide](exit-codes.md) distinguishes an early changed-source warning from a changed image detected during deployment.

The recheck does not lock Windows Update out. A change can still occur between the check and the operation.

### The WIM_READY checkpoint's source binding

The `WIM_READY` checkpoint is the entry point for a resumed execution that skipped Step 2 (resumed at Step 3, then completed the export at Step 4). Under v47 the checkpoint records a fifth field: the SHA256 of the source WIM from which the staged candidate was prepared. On resume, the checkpoint validator compares the recorded hash against the currently available sources (the registered WIM and the LKG). If the recorded hash no longer matches either available source, the checkpoint is invalidated and the candidate is discarded — the source it was prepared from is no longer present with the same bytes, so the staged WIM's lineage cannot be trusted.

Legacy four-field checkpoints written by a pre-v47 build have no source binding and are invalidated on first resume. Checkpoints prepared from a GitHub cold-start also have no source binding (there is no on-disk source to bind to) and are invalidated on first resume as a conservative rebuild. This is not a problem in practice: GitHub cold-start is rare, and the rebuild cost is the same as any other rebuild.

When the source-selection path is skipped because the execution resumed at Step 3, the source hash is recovered at Step 4 by hashing `base.wim` and matching against the registered WIM hash and the LKG hash. If `base.wim` matches neither, the source identity is left unbound and the checkpoint is written without the fifth field, which is the conservative outcome.

**v49 does not change the checkpoint format or the source-hash binding.** The source-ownership classification is a downstream decision that runs after source selection; it does not change what the checkpoint binds to. A checkpoint staged under a v49 run records the same source hash it would have recorded under v48 — the hash of the WIM the source-selection chain chose — and a resume under v49 evaluates the same `Select-BaseWinRESource` result.

### Rationale for the `ScriptVersion` bump

`ScriptVersion` moves from 46 to 47. The four-rule hierarchy permits this without compromising any invariant: the bump is not a gratuitous rebuild trigger, it is the mechanism that converges the fleet on a rebuild the recipe change has already made necessary. Every managed machine performs one full update on its next scheduled run because the `SCRIPT` component of the `DesiredStateId` changed; that is the intended effect, not a side effect.

The rule is: `ScriptVersion` bumps when a change modifies the deployed WIM bytes, the partition layout that gets created, or the `DesiredStateId` inputs. The strip changes the WIM bytes whenever a rebuild happens. On a machine that is already on the current recipe, the strip is a no-op — the image is already normalized — and the deployed WIM is byte-identical to what v46 would have produced. On a machine that would carry accumulated drivers under v46, the strip produces a different WIM. The two cases cannot be distinguished from the fleet without the version boundary.

Without the bump, the fleet ends heterogeneous: machines rebuilt under v46 (or earlier) retain whatever driver packages the lineage had accumulated, and machines rebuilt under v47 carry a stripped image. The `DesiredStateId` is the same string under both cases, so the state file cannot distinguish them, and the deployment identity stops being a reliable fingerprint of the deployed artifact's contents. The v47 bump is the version boundary that forces every machine onto a common footing: every managed machine performs one full update on its next scheduled run, converges on the strip-normalized driver set, and returns to the fast path.

The bump also serves a second purpose: every machine's first v47 run writes a `DeployedWinREMetadata` anchor, so the metadata-based drift detector has a baseline. Without the bump, machines whose existing inputs happened to produce the same DSI would keep running without an anchor.

### What the empirical observation settled

[Microsoft's servicing overview](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/windows-recovery-environment--windows-re--technical-reference?view=windows-11#updating-the-on-disk-windows-recovery-environment) describes adding boot-critical and input drivers from the full OS when replacing WinRE. An empty third-party inventory on a tested image cannot establish what a different update will contain. The manager records the inventory and uses ownership evidence before stripping.

### Residuals named honestly

Four residuals are carried forward under v47:

1. **Concurrent Windows servicing.** A source recheck can detect changes but cannot prevent another writer from changing the source afterward.

2. **`DesiredStateId` does not encode the strip.** The strip is part of the WIM production recipe, not an input to the deployment identity. A machine whose current recipe is unchanged will rebuild under v47 (because `SCRIPT` changed from 46 to 47) and produce a strip-normalized image; a machine whose current recipe would change next month will rebuild once under v47 (from the strip change) and once again under the next `DesiredStateId` change (from the recipe change). The two rebuilds are separate. `DesiredStateId` answers "what recipe should the deployed image reflect?"; the strip answers "what should the base image contain before the recipe is applied?" — the second is not a deployment input in the DSI sense.

3. **Metadata-neutral Dynamic Update drift is undetected as a rebuild trigger.** Microsoft documents that a Dynamic Update may change the contents of a serviced WinRE image without changing its `Version` or `SPBuild`. The v47 drift detector compares servicing metadata, so a DU delivered in that manner will not trigger a rebuild. The `WIM_READY` checkpoint's source-content-hash binding catches it for an in-flight rebuild — a staged candidate whose source is no longer available with the same bytes is invalidated on resume — but a **completed** prior deployment with no in-flight checkpoint will not be flagged by a metadata-neutral DU. In practice a machine whose registered WinRE was serviced by a DU-only update will continue on the fast path until some other deployment input (manifest version, OEM pack version, Windows build, CPU vendor/generation, VMD presence) changes. The pre-strip inventory logging is the field-evidence mechanism by which a wider fleet impact would be recognised.

4. **Offline hardware changes.** `LocalInputsId` was introduced in v48 patch 1. It detects changes to the inputs it covers, but a VMD-only firmware change can still go undetected while offline.

## The v49 pipeline refinements

The v49 release is the largest single release since v48. It does not change the four design invariants, the four control-flow paths, or the eight-step pipeline shape. It narrows what the full-update pipeline will deploy by adding three pre-deployment decisions, closes the standing gap on the native-boot VHDX topology, and exposes a standalone backup and restore action pair. It also rewrites the interactive wrapper (`scripts/WinRE-Manager.cmd`) and adds a temporary crash-recovery scheduled task. This section covers the pipeline-relevant pieces.

The change was driven by the ASUS-incident field case. A machine's controller (`PCI\VEN_8086&DEV_7D0B`) was not in the manifest's VMD patterns, the VMD detector classified the machine as having no VMD hardware, and the earlier pipeline would have deployed a candidate with no driver for the machine's actual storage controller — a recovery environment that boots but cannot see the OS disk. The v49 pre-deployment storage-applicability gate is the direct response: the last refusal before the WIM is written to the active route is a check that every present SCSIAdapter-class device on the machine has at least one INF in the candidate image whose `HardwareID` or `CompatibleID` prefix-matches one of the device's IDs.

The release also responds to a class of source images the v47 strip-and-reinject policy was never designed for. The v47 policy assumed every source was either a manager-deployed image, a manager-lineage image, or an in-box WIM. That assumption held for the shipped source chain, but not for a machine whose registered WinRE had been populated by a vendor servicing tool with third-party drivers. Under v47 the strip would have removed those drivers and injected the manager's recipe; on a machine whose hardware depended on the vendor drivers, that would have regressed the recovery environment. The v49 source-ownership classification preserves such a source.

### Source-ownership classification

The four classes decide whether normal servicing is authorized:

- **`Manager-Owned`** — the staged hash matches a positively owned current or historically bridged `CurrentImageHash`.
- **`Manager-Lineage`** — a valid in-image provenance marker matches known manager lineage.
- **`Foreign-No-Drivers`** — no positive ownership evidence, but no third-party driver packages are present.
- **`Foreign-With-Drivers`** — no positive ownership evidence and third-party drivers are present; preserve the source bytes.

The first three permit the normal strip-and-inject recipe when an update is needed. They do not force image servicing merely because layout repair is needed. `Foreign-With-Drivers` is dismounted with `-Discard` and skips stripping, injection, ResetBase, provenance writes and export.

Patch 5 makes placement independent of those decisions. A preserved source can be copied unchanged to an adequate dedicated partition after a read-only applicability check. An already adequate dedicated source avoids partition work. `ForeignSourceAcceptedHash` records acceptance; it does not grant ownership, and the same hash must not be written into `CurrentImageHash` merely because it was copied.

[Source selection](#source-selection) precedes classification on the servicing path. Unchanged relocation of a previously accepted foreign image pins the accepted hash. Deleting state does not establish manager ownership.

### Never-downgrade storage-driver check

After injection and before ResetBase, the manager compares storage-class drivers against the pre-strip inventory by INF basename. If any candidate driver would be older than the corresponding source driver, the whole servicing candidate is discarded with `-Discard`. The check is conservative; it does not establish a general driver coexistence or ranking policy.

The check applies to OEM and VMD package drivers when the servicing recipe runs. It does not run when a foreign image is preserved before injection, or during unchanged-image relocation. Its purpose is to prevent an older manifest/vendor package from silently replacing a newer driver already present in the source.

The log names each downgrade's INF basename and source/candidate versions. Patch 5 preserves the original bytes, records acceptance separately from ownership, and still evaluates dedicated layout repair. The final outcome is determined by actual route/capacity verification or a reported pending-operation failure, not by the preservation message alone.

### Pre-deployment storage-applicability gate

Step 3 runs `Test-StorageDriverApplicability` after successful injection and the downgrade check, before ResetBase. A controller absent from the manifest's VMD patterns can still require a driver, as the ASUS incident demonstrated.

The manager queries present `SCSIAdapter` devices across the machine. It excludes instance IDs beginning with `{GUID}\` or `SWD\` and includes Hyper-V VMBUS controllers. For each remaining device, at least one hardware ID, compatible ID or instance ID prefix must start with an ID parsed from the mounted image's INF files. A failed device query refuses the candidate. A successful query with no applicable controllers passes. A matching INF does not prove the driver will load.

A Step 3 refusal returns warning 2 before disabling WinRE or replacing partitions. The [Hyper-V validation](testing.md#recorded-hyper-v-validation) documents an early false rejection caused by missing VMBUS parsing and the later successful control boot.

**Preserved-image relocation.** Preserved sources bypass the injection path. The pending executor mounts the protected candidate read-only, checks applicability, then discards the mount. It also runs that check for managed pending work if local inputs changed.

### Native-boot VHDX fail-closed gate

Repair, including DryRun, returns warning 2 when the OS disk is `File Backed Virtual` and another visible disk reports a nonvirtual bus, or when the required topology cannot be established. The gate uses the guest-visible disk inventory. A VHDX file on a hypervisor host does not by itself disqualify an ordinary guest. Backup and Restore dispatch before this Repair-only check.

### Backup and restore actions

The v49 release adds two standalone actions to the production script:

- **`-Action Backup -BackupPath <dir>`** — copies the registered WIM, verifies its hash and attempts to write `backup.json`. A sidecar failure can leave a usable image with warning 2.
- **`-Action Restore -BackupPath <dir>`** — writes a previously captured WIM back to the currently registered route transactionally.

**Backup is non-destructive.** It does not rebuild, replace, or reconfigure the active WinRE route, and it does not write to the state file. It may temporarily assign a drive letter to access a WIM registered through a GLOBALROOT/volume path, and cleans the letter up under the existing temporary-drive-letter machinery.

**Restore requires an existing registered destination.** A matching WIM hash can end Restore successfully even when WinRE is disabled. Use Repair to correct registration or placement. When bytes differ, Restore prepares the target, uses transactional WIM replacement and attempts registration and enablement. It cannot create a partition or invent a route. A failure after replacement can leave the new bytes in place. The resume task, where available, invokes Repair.

A separate branch on the same WIM-deployment failure path (v50 patch 3 follow-up) handles the state-carrying artifacts differently from the success case. The branch captures the target WIM's SHA256 before the deploy attempt and again after the failure. When the two hashes are equal, the target is provably unchanged (untouched, or the transactional rollback restored and hash-verified it), and the branch preserves the state file, checkpoint, and deferral marker because those files still describe the target content. When the two hashes differ, or either hash is unavailable (`Get-LiveWimHash` returns `$null` for both absent and unreadable), the target's content cannot be proven unchanged, and the branch invalidates the three markers so the next run does not trust stale state; the resume-task persist flag is set unconditionally in the invalidate branch, because `reagentc /enable` returning `ok` establishes only that reagentc reports Enabled, not that the target WIM's bytes are intact.

**Neither action runs while a pending deployment owns the recovery material.** Backup leaves deployment identity alone. A Restore that replaces the WIM invalidates the previous state, checkpoint and partition deferral marker. The matching-image shortcut leaves them intact.

### Temporary crash-recovery scheduled task

Live Repair and Restore attempt to register `WinRE Manager - Resume` when a script path is available and staging checks pass. The task invokes Repair. Check both the task and the staged script before relying on automatic recovery.

During `finally`, the manager combines `$Script:ResumeTaskShouldPersist` with the compiled Ctrl+C signal. An unresolved pending record or a covered failure can retain the task even if the Ctrl+C probe is unavailable. A hard kill or reboot can bypass cleanup. When retention is unnecessary, the manager attempts to remove the task and staging. See [persist signals](state-and-idempotency.md#persist-signals) and [troubleshooting](troubleshooting.md#the-temporary-resume-task-is-still-registered-v49).

**Under `$PSCommandPath`-less invocation** — gist bootstrap via `Invoke-RestMethod | Invoke-Expression`, or paste-into-console — the guard in `Register-ResumeTask` logs at INFO and does not register the task. This is by design: those invocation modes have no `$PSCommandPath`, and a run initiated from such an invocation cannot be resumed by the task.

**The task profile** is SYSTEM / highest run level, startup+1m and one-shot T+1h, `StartWhenAvailable`, battery-allowed, no idle requirement, network not required, 24-hour execution limit. The same profile as the primary scheduled task's conservative settings, so a resume run behaves identically to a scheduled run for the purposes of the offline fallback and the fast-path gates.

### Wrapper's stable install location

The `scripts\WinRE-Manager.cmd` wrapper's install option (menu option **5 — Install automatic maintenance**) does not register the task against the operator's local `WinRE.ps1`. It copies the local script to a stable install location at:

```
C:\ProgramData\OEM\WinRE-Manager\WinRE.ps1
```

and registers the task against **that** copy. Patch 5 checks destination ancestry and permissions, stages a protected copy, verifies its SHA256 and holds the installed file against writes/deletion through task registration. Existing untrusted paths are refused. See [deployment](deployment.md#the-wrappers-stable-install-location-v49) for installation and publication-failure behavior. The task survives deletion or relocation of the operator's original files.

The wrapper's removal option (menu option **6 — Remove automatic maintenance**) unregisters the task and leaves the installed copy in place. Reinstallation checks and refreshes that copy.

The stable install location does not participate in the repair pipeline. It is a wrapper-managed artifact, not a state-file field, and it does not affect the `DesiredStateId`.

### Rationale for the `ScriptVersion` bump

`ScriptVersion` moves from 48 to 49. The four-rule hierarchy permits this for the same reason as the v47 bump: the bump is not a gratuitous rebuild trigger, it is the mechanism that converges the fleet on a rebuild the recipe change has already made necessary. Every managed machine performs one full update on its next scheduled run because the `SCRIPT` component of the `DesiredStateId` changed.

The rule is: `ScriptVersion` bumps when a change modifies the deployed WIM bytes, the partition layout that gets created, or the `DesiredStateId` inputs. The v49 refinements satisfy the first branch:

- The source-ownership classification changes what a rebuild produces when the source classifies as `Foreign-With-Drivers`: the WIM is deployed with its own driver set rather than the manager's recipe.
- The never-downgrade check changes what a rebuild produces when a manifest-resolved storage driver would be a downgrade: the WIM is deployed with the existing driver rather than the manifest's version.
- The pre-deployment storage-applicability gate refuses a candidate that does not match the machine's storage controllers, so the pipeline does not deploy a WIM that cannot see the OS disk.

On a machine whose source, manifest, and OEM pack are unchanged from v48 and whose candidate matches the machine's controllers, the pass produces the same output as v48's pass did — the gates' decisions are the same. On a machine whose source classifies as `Foreign-With-Drivers`, or whose manifest resolves a downgrade driver, or whose candidate does not match its controllers, the pass produces a different outcome. The two cases cannot be distinguished from the fleet without the version boundary.

Without the bump, the fleet ends heterogeneous: machines rebuilt under v48 retain whatever the v48 pipeline deployed, and machines rebuilt under v49 carry whatever the v49 pipeline's decisions produced. The `DesiredStateId` is the same string under both cases, so the state file cannot distinguish them.

The bump also ensures every machine exercises the v49 pipeline once and every subsequent rebuild produces an image that is a function of the current recipe only.

v49 also added two optional state fields. `ForeignSourceAcceptedHash` records accepted bytes independently of ownership, including preservation after a detected downgrade. `LineageId` links state to a provenance marker inside a serviced image.

### Residuals named honestly

Four residuals are carried forward under v49:

1. **Applicability checks have limits.** Hardware ID coverage cannot establish driver loading or recovery boot. See [recorded Hyper-V validation](testing.md#recorded-hyper-v-validation) for the exercised controller and image.

2. **The `Foreign-With-Drivers` preservation depends on the classification being correct.** A WIM that a vendor populated with drivers the manager *should* have replaced — because the manager's recipe is the correct one for the hardware — is preserved as-is. The classification is a set-membership test against the source's driver inventory and the state file's `DeployedWinREMetadata` anchor; it does not consult the machine's hardware. A misclassified source is deployed as-is, and the failure mode is a recovery environment whose driver set is not the manager's recipe. The operator's remedy is to make a manager-owned source available.

3. **The never-downgrade check does not compare against Windows Update's own version policy.** The check compares the driver's version against any matching driver already present in the mounted image. If Windows Update delivers a driver with a version that the manager's manifest also carries but at a different revision number, the check will treat the manifest's version as the candidate and compare it against the WU-delivered version. If the manifest's version is older than the source's, the check fires and the candidate is discarded; if it is newer or equal, no downgrade is detected and the injection proceeds. The check assumes a monotonically-increasing version scheme, which is the vendor's convention but not a documented guarantee.

4. **The v49 restore mid-transformation failure paths have not been exercised in the field.** The three paths - the WIM-deployment failure when the re-enable attempt after the failure does not return `ok` (v50 patch 3; a `reboot` result does not confirm WinRE is enabled), `/setreimage` failing after the WIM has been replaced, and `/enable` returning failed/bitlocker after the WIM is in place - are the primary v49 restore coverage gap. All three set the resume task's persist flag and leave the machine with the newly restored WIM on the active route but an incomplete registration. The transactional helper's rollback behaviour on real storage has not been exercised either.

## The v50 durable-state hardening

The v50 patch 1 release does not change the four design invariants, the four control-flow paths, or the eight-step pipeline shape. It hardens the manager's durable state — the config file, the ownership classification, the resume task — against a property of the stock Windows ACL that the earlier releases had not had to consider: **a non-administrator can create a directory under `C:\ProgramData` and become its owner.** The v50 patch 1 release assumes that property explicitly and defends against it in four places.



Patch 3 extended trust checks to include effective access rules and introduced resume staging. Patch 4 excluded inheritance-only rules from checks on the object itself.

### The manager config ownership gate

The single durable settings file at `C:\ProgramData\OEM\WinRE-Manager\manager.json` holds the backup-root catalogue read by `Cleanup-Backups.ps1`. Both the read path (`Get-ManagerConfig`) and the write path (`Set-ManagerConfig`) verify that the directory containing `manager.json` **and its immediate parent** are owned by SYSTEM (`S-1-5-18`) or Administrators (`S-1-5-32-544`).

An untrusted parent can allow replacement of an otherwise trusted child. A forged catalogue could direct an operator toward an unintended directory during Restore or Cleanup. The manager checks both directory levels and the settings file.

The write path additionally runs the checks *before* creating the directory, so a pre-created attacker-owned parent is caught before the manager adds a child to it. An untrusted, unreadable, or unparseable config is treated as absent: the caller gets the empty default, an operator-initiated backup still completes without catalogue registration, and an attacker who swapped the directory cannot inject roots for a later restore or cleanup to use. Writes are atomic via the existing `Write-FileAtomically`.



`Test-PathTrustedForSystem` checks the owner and applicable Allow entries. It skips `InheritOnly` entries, rejects unresolved identities, and limits modification rights to SYSTEM, Administrators and TrustedInstaller. The directory mask checks deletion, child deletion, ownership and permission changes. The file mask also covers data writes and appends. See [the security policy](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/SECURITY.md).

`Cleanup-Backups.ps1` performs the same two-level trust check on the config directory it reads from, and additionally checks the config file itself, matching `Get-ManagerConfig`. The check is duplicated rather than imported from `WinRE.ps1` because dot-sourcing the production script would execute the production pipeline; the duplication is deliberate.

### The resume-script staging design (v50 patch 3)

The temporary task runs as SYSTEM. Its execution target needs protection against changes between registration and execution.

The v50 patch 1 protected-path guard refused to register the task when the script directory granted any write-capable right to `Everyone`, `BUILTIN\Users`, `Authenticated Users`, or `INTERACTIVE`. That guard (and the v50 patch 3 first-revision three-path `Test-PathTrustedForSystem` check that replaced it) shipped a false positive on every development checkout: any script running from a path a non-admin could write was refused, so an interrupted run (WinRE disabled, old recovery partition deleted, deployment incomplete) had no automatic recovery hook.

`Initialize-ResumeScriptStaging` stages the running script at `C:\Recovery\OEM\Resume\WinRE.ps1` in a directory created with an explicit SYSTEM and Administrators DACL and inheritance disabled. It verifies the bytes and checks the staged file and directory with `Test-PathTrustedForSystem` before registration.

The staging directory and the temporary resume task share a lifetime: `Remove-ResumeScriptStaging` is called from the `finally` block at the same point `Unregister-ResumeTask` is, under the same persist guard. A self-staging case (the resume task itself firing and re-invoking the script from the staged path) is detected by comparing the running script's full path to the staged path and is short-circuited: the file is reused in place after its DACL is verified.

**Parent permissions matter.** The checks on `C:\Recovery` and `C:\Recovery\OEM` can log a warning without blocking registration. A user with sufficient rights on a parent may replace the staged directory after registration. Inspect the warning even after a successful Repair. The [post-release field results](testing.md#field-results-after-release) include this warning.

Failed staging skips new registration. If the staging path is unsafe, the manager tries to remove the existing task and confirm its absence. An unresolved risk stops live work with fatal 3. An ordinary registration failure can leave a prior task in place. Check the actual registration and staged file.

### Empty-parent cleanup

`Remove-EmptyWorkspaceParent` removes the now-empty parent directory left behind by workspace cleanup. The workspace convention is `<volume>:\Temp\WinREWork`; after the workspace is removed, `<volume>:\Temp` is left empty. The cleanup removes the parent only when its leaf name is exactly `Temp`, it is completely empty, and it is not a drive root. An arbitrary empty parent directory is never removed. Called from four sites in `Main`.

`Cleanup-Backups.ps1` applies the same pattern to the backup hierarchy: `C:\Backup\WindowsRE` is removed if it is empty, and `C:\Backup` is then removed if it too is empty. The child's leaf must match the timestamped-backup convention (`yyyy-MM-dd_HHmmss`) before removal, and the same safety rules apply — never a drive root, never a reparse point, never a non-empty directory. `Remove-IfEmptyDirectory` is the single gate for the cleanup helper's empty-directory removals; the function refuses an empty path, a drive root, a non-container, a reparse point, an unreadable directory, a non-empty directory, or an unremovable directory.

### Destination-volume free-space preflight on backup

`Invoke-BackupAction` verifies that the destination volume has room for the WIM plus a 100 MiB margin before creating the destination directory or starting the copy. The check runs after the source WIM's size and hash are known.

If the destination drive letter resolves to a local volume, `Get-Volume` provides the free-space value. If the drive is not an `MSFT_Volume` — a mapped network drive is the common case — `Get-PSDrive` provides it. If neither resolves, the check is skipped and the copy proceeds with any space-related failure surfaced by `Copy-Item`. A drive letter that resolves to nothing is a genuine error and the backup aborts before any file is written.

### UNC resolution for mapped-drive backup paths

`Add-ManagerBackupRoot` resolves a mapped drive-letter path to its UNC form via `Get-PSDrive.DisplayRoot` before writing the root to `manager.json`. A mapped drive is a session-specific DOS device mapping; a later run may map the same letter to a different share, making the catalogue entry point at the wrong location. The UNC form is stable. If `DisplayRoot` is empty — a local drive, a `subst`, or a mapping not visible to the elevated process — the drive-letter path is kept, which is no worse than the pre-v50 behaviour.

### The ownership migration hash bridge

`Get-SourceOwnershipClassification` now takes `-HistoricalImageHash` and `-HistoricalLineageId`. The Manager-Owned classification matches the staged source hash against the current `state.CurrentImageHash` **or** a historical `CurrentImageHash` read from a stale state file across a version boundary. The Manager-Lineage classification requires the marker's `LineageId` to match a known current or historical lineage identifier; a marker whose `LineageId` matches no known value is treated as absent.

`Get-StaleWinREStateFields` reads historical hash and lineage evidence without accepting the old deployment as current. The historical manager hash can also validate an LKG. Neither historical value bypasses the ordinary DSI check.

The bridge exists because the v50 `ScriptVersion` bump (49 → 50) is itself the reason a machine's previously-recorded `CurrentImageHash` no longer matches the current run's expectation. Without the bridge, the first v50 run on a machine whose state file was written by v49 would read the stale state file, reject it as DSI-mismatched, and classify its own prior deployment as `Foreign-With-Drivers` — preserving a source the v49 manager had deployed and normalized. The bridge restores Manager-Owned recognition across exactly the version boundary the release introduces. `Get-StaleWinREStateImageHash` is replaced by `Get-StaleWinREStateFields`.

### Rationale for the `ScriptVersion` bump

`ScriptVersion` moves from 49 to 50. The rule is the same one that has governed every previous bump: `ScriptVersion` bumps when a change modifies the deployed WIM bytes, the partition layout that gets created, or the `DesiredStateId` inputs. The v50 patch 1 change does not itself alter the deployed WIM bytes or the partition layout — the pipeline's decisions on an unchanged machine are the same as they were under v49 — but it does change the `SCRIPT` component of `DesiredStateId` (49 → 50), and it does so deliberately: the version boundary is what triggers the ownership migration bridge on machines whose state file was written by v49 or earlier, and what ensures the newly added manager config helpers, protected-path guard, and empty-parent cleanup are exercised on every machine.

Without the bump, the migration bridge would not fire on the machines it exists for, and the fleet would be split between machines whose ownership classifier had run against the current state file (post-bump machines) and machines whose ownership classifier had run against a state file the current process could not fully read (pre-bump machines still on the old fast path). The bump converges both onto the same pipeline.

`ScriptPatchLevel` resets to `"1"` in the v50 generation. It is not a `DesiredStateId` input, so it does not force a second rebuild.



**v50 patch 3 does not bump `ScriptVersion`.** The v50 patch 3 release hardens the manager config trust gate, replaces the v50 patch 1 resume-task protected-path guard with a resume-script staging design, and closes six correctness gaps. None of those changes the deployed WIM bytes, the partition layout, or the `DesiredStateId` inputs. A machine that ran v50 patch 2 continues on the fast path.

### Residuals named honestly

Three residuals are carried forward under the v50 generation:

1. **The manager config ownership gate's TOCTOU window.** Between the two-level owner check and the actual file read or write, a hostile actor with the ability to delete-and-recreate directories under `C:\ProgramData` could theoretically swap the directory again. Perfect closure would require holding a directory handle open across the check-and-read sequence, using Windows primitives PowerShell does not expose cleanly. The residual impact is bounded: the attacker would need continuous control of the parent directory, which the parent-level check is specifically there to prevent, and the effect of a successful attack is bounded to redirecting the backup-root catalogue — not arbitrary code execution.

2. **The resume-script staging design does not cover a post-staging replacement.** If the staging directory's DACL is verified at registration time but the staged file is later modified by a principal with the rights to modify it, or if the SYSTEM task's execution target at `C:\Recovery\OEM\Resume\WinRE.ps1` is swapped for a different file after the final trust check but before the task fires, the staging design does not catch it. The check is a registration-time verification, not a continuous protection. The mitigation is the same as the general design's: the task is a per-run safety net, and a machine whose administrator cannot be trusted not to modify files under `C:\Recovery\OEM\` is a machine whose trust model the resume task's protections were never going to hold up against. The v50 patch 1 protected-path guard had a different residual (a script in a non-admin-writable directory that a non-admin could replace after the ACL check); the staging design narrows it by placing the execution target under a SYSTEM/Administrators-owned directory whose DACL is set at creation and re-verified before registration.

3. **The ownership migration bridge's Manager-Lineage half is limited to v49-and-later state files.** The bridge works for Manager-Owned across any state file generation that carries a `CurrentImageHash` — the field has been part of the state file schema since well before v49 — so a v48-or-earlier state file also supplies a historical image hash, and a machine whose registered WinRE image is unchanged from its prior deployment is recognized as `Manager-Owned`. Only the Manager-Lineage half is limited to v49-and-later state files, because v48 and earlier did not write the `LineageId` field. The practical outcome is unchanged: a state file written by v48 or earlier already fails the v50 `DesiredStateId` comparison, so such a machine rebuilds from source regardless of the classification. `Get-StaleWinREStateFields` reads whichever stale state file is currently on disk, so its historical value tracks the last version that wrote it.

## The fail-closed principle (v49 patch 2)

A safety check that cannot complete is never interpreted as a safe result. Every safety guard either positively confirms the safe state or refuses.

The principle was made explicit in v49 patch 2 after a peer review identified the same defect shape in four separate guards. In each case, the guard's underlying query could fail — through a thrown exception, an enumeration error, an unreadable property, or a PowerShell pipeline-enumeration collapse of an empty array — and the failure produced the same in-memory result as a successful but negative query. The guard then proceeded as if the safe state had been positively confirmed.

The four corrected sites:

- **The native-boot VHDX disk enumeration** (`Test-NativeBootVirtualTopology`). The unfiltered disk inventory previously used `-ErrorAction SilentlyContinue`; a thrown `Get-Disk` was indistinguishable from "no other disks present," and the function fell through to the hypervisor-guest verdict that permits destructive partition operations. The enumeration is now wrapped in a `try/catch` with `-ErrorAction Stop`; a thrown error marks the topology indeterminate and refuses. An unreadable `BusType` on any other disk is treated symmetrically.

- **The post-deletion partition verification** (two call sites: `Ensure-AdequateRecoveryPartition`'s deletion loop and `Remove-OrphanPartition`). The prior form queried the specific partition with `-ErrorAction SilentlyContinue` and treated `$null` as "partition deleted." A thrown query, suppressed by `-ErrorAction SilentlyContinue`, produced the same `$null` result and was indistinguishable from the "gone" case. Both sites now enumerate the target disk with a terminating query and confirm the target partition is not among the results; a query failure is treated as "not-confirmed-removed (fail closed)" and the corresponding failure branch runs.

- **The WinRE status determination** (two call sites: the destructive sequence in `Ensure-AdequateRecoveryPartition` and the transactional replacement in `Invoke-RestoreAction`). The prior form treated any status other than `Enabled` as the "no disable step required" case. An indeterminate status — reagentc output the parser could not classify, such as a non-English OS — would have skipped both the location-resolution guard and the `reagentc /disable` block, allowing the destructive sequence to proceed without the normal assurance that the active route had been identified and WinRE disabled. Both sites now refuse on any status that is neither `Enabled` nor `Disabled`.

- **The storage-controller enumeration** (`Get-StorageControllerDevices`). The function's terminal return was `@($result)`. PowerShell enumerates a returned empty array into zero pipeline objects, so the caller received `$null` and could not distinguish "successfully empty" from "enumeration failed" (the function's other return path returns literal `$null`). The applicability gate's `if ($null -eq $controllers)` branch then fired for a successfully-empty enumeration, causing the candidate image to be rejected on a machine with no SCSIAdapter-class devices. The function now uses `return ,$result` (the unary comma operator), which preserves the empty array as a single object; the caller's `.Count -eq 0` branch handles it as the documented "nothing to verify" case.

The first three sites are cases where a failed query could authorize destructive work. The fourth is a case where a successful-but-empty query caused a spurious refusal — a false negative rather than a false positive — but the fix is the same shape: the function now returns a value that its caller can classify, rather than a value that collapses under PowerShell's pipeline-enumeration rules.

The four corrections do not change the pipeline's control-flow shape, the eight steps, the four design invariants, or any of the control-flow invariants that follow. They tighten the behaviour of existing guards under transient failure conditions. The corrected behaviour is what those guards were always intended to produce; the pre-patch behaviour was a defect that the review surfaced.

**A fifth instance of the same class was closed in v50 patch 4.** The former inline Step 5 block in `Main` disabled WinRE only for the exact status `Enabled`, allowing an unclassified status to reach deployment. Patch 4 added a known-status guard with fatal exit and resume-task retention. Patch 5 replaces that inline deployment block: `Main` refuses an indeterminate status before fast-path, enable-only or servicing decisions, and `Invoke-PendingWinREDeployment` checks again before target preparation and route switching. Its direct status guards return fatal 3; later caught failures report according to the verified route and mutation phase. The pending executor arms task retention on entry. This preserves the fail-closed property without retaining the old Step 5 variable or log signature.

## Control-flow invariants

These checks are grouped by the release that introduced them. For execution order, see [the pipeline](#the-pipeline).

1. **A single adequate type-coded recovery partition on the OS disk is the target layout.** Fast-path and enable-only decisions require current layout assessment. Cleanup retains the existing VM/topology, bus, virtual-media and 2 GiB safety boundaries, so protected secondary-disk partitions may remain. A Recovery/WINRE label alone never authorizes reuse or deletion. OS-fallback remains a constrained remediation state.

2. **Failed transitions attempt size restoration and report partial rollback honestly.** Post-shrink failures use `Remove-OrphanPartition` or `Restore-OSPartitionSize` as appropriate. A failed restore sets `$Script:GeometryRestoreFailed`; the operation cannot claim a verified final layout. The pending journal and independent WIM survive. Restoring C: or an anchor's size cannot recreate a deleted recovery partition or its contents.

3. **Deployment state never invents manager ownership.** A newly serviced managed candidate requires successful injection and verification. Copy-only relocation of an already positively owned current image can retain its ownership without servicing. Preserved foreign bytes use `ForeignSourceAcceptedHash` and never become `CurrentImageHash` through acceptance or relocation. Completion verifies the actual route, bytes and capacity before persisting completed state.

4. **Incomplete servicing stops before export.** If `$Script:ImageInjectionComplete` remains false after Step 3, Repair resets the checkpoint to Step 2, removes the incomplete images and returns warning 2 before partition replacement or changes to registration.

5. **Component cleanup runs on the mounted image before export, and is non-fatal.** `dism /cleanup-image /StartComponentCleanup /ResetBase` runs inside Step 3 after successful injection and before the dismount, gated on `$Script:ImageInjectionComplete`. The size benefit is not realised until Step 4's `dism /Export-Image` writes a fresh `.wim`. ResetBase failure is logged and the pipeline continues. ResetBase makes the image unserviceable for rollback, which is acceptable for a recovery image that is rebuilt from source whenever the `DesiredStateId` changes. This is the v44 patch 2 addition.

6. **Prepare the actual target.** An encrypted OS volume does not veto dedicated recovery work. The manager never suspends or decrypts C: for this purpose.

   - The dedicated layout check requires confirmed decryption. A suitable but encrypted recovery partition may still be selected for reuse and decrypted in place.
   - `Set-RecoveryPartitionReadyForWinRE` checks the dedicated target, retries an indeterminate reading once, then runs `manage-bde -off` if it still cannot confirm decryption. It polls every five seconds for up to 300 seconds. Failure to confirm readiness stops the switch.
   - Deploying to the OS volume instead requires `Test-VolumeEncrypted` to return exactly `$false`. Encryption, including encryption in progress, or an indeterminate result blocks this fallback.

7. **New recovery partitions are created with the recovery type code already applied.** `New-Partition` passes `-GptType {de94bba4-06d1-4d40-a16a-bfd50179d6ac}` (GPT) or `-MbrType 0x27` (MBR) at creation time (v43 patch 5). This closes the window between `New-Partition` and `Set-RecoveryPartitionAttributes` during which the partition is a plain Basic Data partition. `Set-RecoveryPartitionAttributes` still runs after format to apply the GPT attributes (`0x8000000000000001` — PLATFORM_REQUIRED + NO_DRIVE_LETTER); it is idempotent on the type code.

8. **Self-referential file operations are guarded.** Any block that deletes a file and then writes to the same path (or copies another file onto it) checks first that the source and destination are not the same file (by `[System.IO.Path]::GetFullPath`). This guards against the v42 "fallback copy ate its own source" bug.

9. **Checkpoint advancement requires injection success.** A checkpoint that says "step 3 completed" is only written when image injection actually completed. This is v43 patch 4's fix.

10. **Setup state gates Repair and Restore.** The pending record is inspected first, and Backup dispatches before the setup check. A nonempty `ImageState` other than `IMAGE_STATE_COMPLETE` defers live Repair and Restore before resume staging or partition work.

11. **A `reagentc /enable` failure on the enable-only path does not fall through to full update, and does not loop forever.** When the deployment is current and only the enable step fails, the enable-only path increments the state-file counter and exits `EXIT_WARNING` without attempting a rebuild. After three consecutive failures the loop-breaker fires and exits `EXIT_FATAL`, requiring manual intervention.

12. **The state file never records `DeployedDiskNumber` or `DeployedPartitionNumber` as `0` for OS-fallback states.** The `Write-WinREState` parameters are `[object]` typed and the conditional that populates the state file checks `$null -ne` before the integer comparison, so a `$null` argument does not coerce to `0` and write a misleading `"DeployedDiskNumber": 0` into the state file. This is the v44 patch 1 fix.

13. **Live Repair and Restore require the exclusive lock.** A resumed Repair takes the same lock. DryRun skips it. Backup may continue after a non-I/O setup error. The outer `finally` block releases a held lock after cleanup, and Windows releases it on process exit.

14. **Offline fallback uses the saved DSI.** It compares `LocalInputsId` when available. VMD-only hardware changes remain outside that comparison. See [the offline guard](#offline-guard).

15. **VMD hardware presence detection is fail-closed.** When the manifest is available, the script determines VMD hardware presence by enumerating present PnP devices that match the union of the manifest's `requiredDevices` patterns. If `Get-PnpDevice` reports an error during the query, the run treats VMD presence as **indeterminate** rather than as absent, and defers with `EXIT_WARNING` before committing any state. This is the v44 patch 6 addition.

16. **Only a type-coded recovery partition on the OS disk is authoritative.** Every decision the script makes about recovery partitions — reuse, fast-path counting, active-location classification, final verification, deletion authorization, stray cleanup — reads from a single rule: the partition must carry the recovery GPT type GUID `{de94bba4-06d1-4d40-a16a-bfd50179d6ac}` or the MBR type code `0x27`. This is the v44 patch 7 addition.

17. **The shrink runs in the reversible window, before route destruction.** The v45 patch 1 reorder moves the pre-shrink (with its sleep and defrag retries) ahead of `reagentc /disable` and ahead of any partition deletion. A shrink failure at this point returns `Deferred` with the old registration unchanged. The pre-shrink free-space check is fail-closed: if the resize target's volume cannot be read, the run defers rather than proceeding on the assumption that the partition supported-size preflight is sufficient. As of v48 patch 1 the resize target is C: on the ordinary path, or the validated intervening anchor — typically D: — on the `C: | D: | Recovery` path; the deferral reason names which (`OS partition (C:)` or `anchor partition (disk X part Y)`).

18. **Plan from the resize boundary.** The planner reserves 1 MiB at disk end, aligns the managed extent and calculates the recovery start from the required bucket size. The preceding boundary is normally C: or, on the supported intervening layout, a validated anchor. The manager verifies actual geometry after a shrink and checks identity, offset, size, adjacency and extent after creation.

19. **Post-delete extension has a safe fallback that prioritizes WinRE deployability over exact geometry.** When the plan calls for extending C: into the space the old recovery partitions occupied, the extension runs after deletion. If extension fails, the script re-queries C:'s current end, computes the largest recovery partition that fits between the current C: end and `AlignedManagedExtentEnd`, and places the recovery partition there with a non-fatal warning. The v47 patch 2 addition sizes that partition to `min(AvailableSize, 2 GiB)`: it fills the available extent in the common case (the surplus after a failed extension is typically a few hundred MiB, well under the ceiling) and only leaves a trailing unallocated extent when the surplus exceeds 2 GiB. The ceiling is what matters, not the plan's bucket size.

20. **The pending executor checks bounded backoff.** A `Capacity` marker records insufficient projected space without suppressing a fresh assessment. A matching `Execution` marker can delay a retry only while `RetryAfterUtc` is in the future and within one hour. Legacy markers do not suppress retries. A paused attempt returns fatal 3 if it entered beyond `Prepared` and the previous route cannot be verified. Clearing a marker never cancels the journal.

21. **Deletion failure triggers separate size and registration recovery attempts.** The active partition is ordered last if it belongs to the deletion set. The manager attempts to restore C: or the intervening anchor and to re-establish the previous registration where possible. Neither result proves the other.

22. **The destructive sequence fails closed if the active WinRE route or the OS partition cannot be resolved.** Two guards, both v46 patch 2. The **pre-deletion resolver guard** refuses the sequence if WinRE was `Enabled` and its registered location cannot be resolved to a partition. The **layout-assertion fail-closed branch** refuses the layout if `Get-OSPartition` returns nothing. Both refuse to proceed when the state cannot be established, rather than proceeding on the assumption that the missing state is benign.

23. **Build numbers serve different purposes.** Ordinary Repair logs the registered version and, where readable, checks the WIM build for an OS-family mismatch. Verified deployment logs the resulting WIM build. Only the running OS build contributes the `OS` field of the DSI.

24. **Rebuilding requires a verified clean third-party driver inventory.** A failed strip stops the servicing path before injection, export, partition replacement or registration changes. Preserved foreign sources bypass both stripping and injection.

25. **Local selection guards against regression.** The [source selector](#source-selection) favors a hash-validated LKG when it is newer or comparison is indeterminate. A WIM found by loose discovery alone does not qualify.

26. **Repair rechecks the registered source during staging and before switching an enabled route.** See [the race detector](#the-pre-disable-race-detector) for its limits.

27. **The WIM_READY checkpoint is bound to the source-content hash that produced the staged WIM.** On resume, the recorded source hash must still match an available source (the registered WIM or the LKG) or the checkpoint is invalidated. Legacy four-field checkpoints, and checkpoints prepared from a GitHub cold-start, are invalidated on first resume. When a resume from Step 3 needs to bind the source at Step 4, the source hash is recovered from `base.wim`. This is the v47 addition.

28. **Managed image drift uses servicing metadata.** A changed `Version` or `SPBuild` can trigger servicing, as can unreadable or missing metadata. A byte difference alone does not. A matching accepted foreign hash follows preservation logic. Both paths still require suitable layout for a fast exit.

29. **Every source image carries an ownership class, and the strip-and-reinject pipeline runs only when the class permits.** The four classes are `Manager-Owned`, `Manager-Lineage`, `Foreign-No-Drivers`, and `Foreign-With-Drivers`. A `Foreign-With-Drivers` source is preserved as-is: the strip stage is skipped and the current recipe is not injected. The other three classes proceed through the strip and injection as in v47/v48. The classification gate narrows the v47 strip-everything policy to sources the manager itself deployed or in-box images with no third-party drivers. This is the v49 addition.

30. **A candidate image that would inject a storage driver older than one already present in the mounted image is discarded.** The never-downgrade check runs after injection is confirmed complete, before ResetBase and before the applicability gate. Each storage-class driver in the final image is compared against the pre-strip inventory by INF basename; if any post-injection driver would be older, the whole candidate is discarded — the mounted image is dismounted with `-Discard`, the source is preserved, a successful preserved commit records `ForeignSourceAcceptedHash`, and patch 5 independently evaluates layout remediation. The check does not apply to a source classified as `Foreign-With-Drivers`, where the recipe is not injected. This is the v49 addition.

31. **Storage applicability checks for matching driver IDs.** See [the controller check](#pre-deployment-storage-applicability-gate) for device exclusions, the preserved-image path and the limits of an INF match.

32. **Repair checks native-boot topology.** The [VHDX gate](#native-boot-vhdx-fail-closed-gate) also runs during a Repair preview. Backup and Restore dispatch earlier.

33. **The resume task invokes Repair.** Live Repair and Restore attempt registration with boot +1 minute and one-shot +1 hour triggers. Whether automatic retry runs depends on registration, staging, retention and Task Scheduler. See the [current persist contract](state-and-idempotency.md#persist-signals).

34. **Backup and Restore are separate actions.** Both require a clear pending journal. Backup leaves ordinary state unchanged. Restore can skip replacement when the bytes already match. See [backup and restore actions](#backup-and-restore-actions) for state invalidation and recovery limits.

35. **A safety check that cannot complete is never interpreted as a safe result.** Every safety guard either positively confirms the safe state or refuses. This is the v49 patch 2 addition; it was made explicit after a review identified the same defect shape in four separate guards: the native-boot VHDX disk enumeration, the post-deletion partition verification (two call sites), the WinRE status determination (two call sites), and the storage-controller enumeration. Each guard's underlying query could fail in a way that produced the same in-memory result as a successful-but-negative query, and the guard then proceeded as if the safe state had been positively confirmed. Each site was corrected to fail closed independently. The principle is stated in the production script's `.NOTES` block as the "Fail-closed principle", so future safety checks are written against it from the start.

36. **The same trust policy applies in three places.** Keep the [manager config trust checks](#the-manager-config-ownership-gate) synchronized in `WinRE.ps1`, `Cleanup-Backups.ps1` and the elevated wrapper payload. See [the contribution rule](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/CONTRIBUTING.md#the-three-copy-trust-check-invariant).

37. **The SYSTEM task executes the staged copy.** Unresolved unsafe staging can block live Repair or Restore. [Parent directory warnings](#the-resume-script-staging-design-v50-patch-3) alone do not block registration.

38. **The empty parent directory left behind by workspace cleanup is removed, but only when its leaf name matches the workspace convention.** After `Remove-EmptyWorkspaceParent` removes `<volume>:\Temp\WinREWork`, the parent `<volume>:\Temp` is removed only when its leaf name is exactly `Temp`, it is completely empty, and it is not a drive root. An arbitrary empty parent directory is never removed. `Cleanup-Backups.ps1` applies the same pattern to the backup hierarchy (`C:\Backup\WindowsRE` and its parent `C:\Backup`), with the additional constraint that the child's leaf must match the timestamped-backup convention (`yyyy-MM-dd_HHmmss`) before removal. `Remove-IfEmptyDirectory` is the single gate for the cleanup helper's empty-directory removals: it refuses an empty path, a drive root, a non-container, a reparse point, an unreadable directory, a non-empty directory, or an unremovable directory. This is the v50 patch 1 addition.

39. **The backup destination is preflighted for free space before the destination directory is created.** `Invoke-BackupAction` verifies that the destination volume has room for the WIM plus a 100 MiB margin before creating the destination directory or starting the copy. The check runs after the source WIM's size and hash are known. If the destination drive letter resolves to a local volume, `Get-Volume` provides the free-space value; if it is a mapped network drive (an `MSFT_Volume` the Storage module cannot see), `Get-PSDrive` provides it. If neither resolves, the check is skipped and the copy proceeds with any space-related failure surfaced by `Copy-Item`. A drive letter that resolves to nothing is a genuine error and the backup aborts before any file is written. This is the v50 patch 1 addition.

40. **A mapped drive-letter backup path is resolved to its UNC form before being written to the manager config.** `Add-ManagerBackupRoot` resolves a mapped drive-letter path to its UNC form via `Get-PSDrive.DisplayRoot` before storing the root in `manager.json`. A mapped drive is a session-specific DOS device mapping; a later run may map the same letter to a different share, making the catalogue entry point at the wrong location. The UNC form is stable. If `DisplayRoot` is empty — a local drive, a `subst`, or a mapping not visible to the elevated process — the drive-letter path is kept, which is no worse than the pre-v50 behaviour. This is the v50 patch 1 addition.

41. **Historical hash and lineage can identify manager-owned sources.** A stale manager hash can also validate a local LKG. The [migration bridge](#the-ownership-migration-hash-bridge) does not restore stale state as the current deployment.

42. **The non-OS-disk recovery-partition sweep is suppressed under a detected or indeterminate hypervisor, and mounted VHD/VHDX disks are preserved individually.** `Remove-StrayRecoveryPartitions` calls `Test-RunningInVirtualMachine` before its disk loop. When the helper returns `$true` (a known hypervisor signature matched against `Win32_ComputerSystem` Manufacturer/Model) or `$null` (indeterminate; fail closed), the entire sweep is skipped and any recovery partitions on non-OS disks are preserved. When the sweep does run — physical machine, no hypervisor signature — any non-OS disk whose `BusType` is `File Backed Virtual` is preserved individually: a mounted VHD/VHDX may contain another installation's recovery environment. The OS-disk repair path is unaffected by either suppression: it operates only on the OS disk. This is the v50 patch 2 addition.

43. **`SCSI` is admitted to the workspace bus allowlist only for the running OS volume.** `Get-WorkDirCandidates` accepts the running OS volume's `SCSI` bus (the common topology inside a Hyper-V guest) while continuing to exclude non-OS `SCSI` volumes, because a host physical disk passed through to a guest can also report `SCSI` and the workspace holds temporary servicing files rather than deletion targets. This is the v50 patch 2 addition.



44. **The non-OS-disk recovery-partition sweep positively verifies each deletion with a terminating re-query.** After `Remove-Partition` returns, the function re-queries the target disk with `Get-Partition -DiskNumber $disk.Number -ErrorAction Stop` and confirms the target partition is absent before recording the deletion as confirmed. A query failure is treated as not-confirmed-deleted (fail closed): the partition is added to the failed list, `$Script:nonFatalWarning` is set, and the function returns `$false`. This closes the same class of fail-open the v49 patch 2 changes closed on the main destructive deletion loop, extended to the non-OS sweep. This is the v50 patch 3 addition.



45. **The GitHub base-WIM cold-start rejects an empty archive-parts list with a named reason.** `Get-GitHubBaseWinRE` enumerates the folder's contents and filters for the `Winre.7z.NNN` parts. If the folder is reachable but its contents no longer match the expected filename pattern, the function logs `Get-GitHubBaseWinRE: no winre.7z.NNN archive parts found at <url>` and returns `$false` rather than indexing `$parts[0]` on an empty array. This is the v50 patch 3 addition.



46. **Recovery-volume drive-letter normalization is scoped to the OS disk and fails closed on a provider error.** The block that removes drive letters from volumes labelled `Recovery` or `WINRE` requires the volume's partition to be on the OS disk, matching the same OS-disk scope the v50 patch 2 sweep suppression boundary uses. The `\Windows` presence check is wrapped in a try/catch that logs the failure and skips removal for that volume; an indeterminate result is treated as "do not remove" rather than "not a system volume". Adding `-ErrorAction SilentlyContinue` would have been worse than the try/catch: `$false` on error would pass the `-not` check and remove the letter on a volume whose contents were never verified. This is the v50 patch 3 addition.



47. **`Add-ManagerBackupRoot` preserves volume roots and does not append a trailing separator when the relative path is empty.** `[System.IO.Path]::GetFullPath('E:\').TrimEnd('\\')` returns `E:`, which is drive-relative in PowerShell and does not match the mapped-drive resolution regex (which requires a backslash after the colon). The function preserves a path whose full form is exactly a volume root (`X:\` or `X:`) and trims trailing separators only from ordinary directory paths. The mapped-drive UNC conversion appends the relative path only when the relative path is non-empty, so a bare volume root stores `\\server\share` rather than `\\server\share\`. This is the v50 patch 3 addition.



48. **Workspace volume enumeration is fail-closed with a named reason.** `Get-WorkDirCandidates` wraps its `Get-Volume` call in a try/catch that logs a named reason and returns an empty candidate list, so the caller defers cleanly with the standard "no eligible fixed NTFS workspace" message rather than aborting FATAL. The log line makes the enumeration failure distinguishable from "enumeration succeeded but found nothing eligible". This is the v50 patch 3 addition.

49. **Partition-plan size arithmetic uses `-gt` comparisons on `[int64]` operands, never `[Math]::Max`/`Min` with mixed `Int32`/`Int64` arguments.** PowerShell binds the literal `0` in `[Math]::Max(0, $delta)` as `Int32` and selects the `Max(Int32, Int32)` overload, then converts `$delta` to `Int32` for the `val2` parameter — which throws before `Max` can run when `$delta` is outside the `Int32` range (about 2.1 GB in either direction). The field failure: Surface Pro 3, 2026-10-16, three type-coded recovery partitions on disk 0, about 4.9 GB extend delta, fatal `Cannot convert argument "val2", with value "-5262802944", for "Max" to type "System.Int32"`. Every subsequent invocation crashed identically, defeating the self-healing resume task. The fix in `Get-PartitionPlan` replaces `[Math]::Max(0, ($osSize - $plannedOSSize))` and `[Math]::Max(0, ($plannedOSSize - $osSize))` with explicit `if ($x -gt $y) { [int64]($x - $y) } else { [int64]0 }` forms. The harness guards the fix with a source-pattern assertion (check 21) and a behavioral Int64 regression test (check 22). This is the v50 patch 4 addition.

## Where the design choices bite

The design has trade-offs that matter when interpreting a run.

- **A fast result can still involve cleanup.** Live Repair can remove drive letters and delete eligible recovery partitions on other disks. Check the preview and disconnect unrelated drives before running it.
- **Placement and ownership are independent.** An image the manager should preserve can still need more room. An accepted foreign image retains its own hash and driver set even when relocated.
- **Dedicated storage takes priority.** The manager may shrink Windows or one validated intervening partition before deleting an old recovery partition. Failure after deletion can leave recovery unavailable. Check the [layout rules](recovery-partition.md) and [recorded failure tests](testing.md#recorded-hyper-v-validation).
- **Offline does not mean read-only.** Repair can use local state for registration or unchanged-image relocation. A protected pending deployment takes priority over the ordinary manifest fetch.
- **Verification has limits.** Registration, matching bytes and a suitable partition cannot prove that the machine will boot into recovery or unlock its Windows volume. Test recovery on representative hardware.
- **Automatic retry depends on a trusted script and a working task.** Keep the journal and protected image together until Repair verifies the route and saves state. See [the persistence rules](state-and-idempotency.md#persist-signals).

## A note on the field failures

The v43 patch 5 change was driven by two field failures on the same day, both on Windows 11 build 26200 with Device Encryption mid-encryption:

- **Dell Latitude 3550** (Intel Core Ultra 5 125U) — `VolumeStatus=EncryptionInProgress` at 73.6% when the script ran.
- **HP ProBook 450 15.6 inch G10** (Intel Core i7-1355U) — same state, same failure sequence.

Both machines lost their dedicated recovery partition and had WinRE disabled. The recovery procedure is documented in [troubleshooting.md](troubleshooting.md).

After the further revision landed, two more Dell machines ran against a mid-encryption state:

- **Dell Pro Slim QCS1250** (Intel Core Ultra 5 235) — startup gate fired, machine unchanged, exit code 2.
- **Dell Vostro 16 5640** (Intel Core 7 150U) — same.

The further revision 5 change to target-volume-based preparation was driven by a different field observation, made on the same day:

- **Same-machine test on 2026-09-29** — with C: in the `FullyEncrypted`/no-protectors state, `reagentc /enable` against a dedicated recovery partition succeeded while `reagentc /enable` against the OS volume failed on the same machine in the same session. This is the observation that inverted the policy.

The further revision's Audit Mode guard was motivated by a separate field case:

- **Dell Latitude 5530** (12th Gen Intel i7-1265U, Windows 11 build 26200). Machine was in Audit Mode when the script first ran. The deployment completed successfully through Step 5, `reagentc /enable` failed with `0x4c7` on two consecutive runs, and the state file recorded the deployment as complete. After the user completed OOBE and ran `reagentc /enable` manually it succeeded on the first attempt with the same WIM.

The v44 patch 4 field observation:

- **Dell Latitude 3550, 2026-09-30 12:29–12:40.** Two `WinRE.ps1` processes ran simultaneously on the same machine, one exiting on `Cannot rename because item at 'C:\Temp\WinREWork\winre.wim' does not exist.`

The v44 patch 5 field observation:

- **ASUS desktop, 2026-09-30 13:22.** A healthy machine exited `FATAL ERROR: The remote name could not be resolved: 'gist.github.com'` on a transient DNS failure.

The v45 patch 1 field runs:

- **ASUS PRIME H510M-D, 2026-10-01 23:48–23:51.** The first run took the reuse path. Second run took the fast path; a further pair of fast-path runs followed on 2026-10-02 08:50.
- **Hyper-V VM, Windows 11 Pro 26300, GPT, 2026-10-02 08:56–08:58.** First end-to-end exercise of the v45 destructive path.
- **Hyper-V VM, Windows 10 Pro 19045, MBR, 2026-10-02 09:41–09:43.** First MBR machine and first Win10 field data.
- **Hyper-V VM, Windows 10 Pro 19045, MBR, 2026-10-02 09:47 — concurrent-instance test.** First field exercise of the v44 patch 4 program-lock contention path.

The v46 patch 1 fix was driven by the first v45 destructive-path *failure* on physical hardware, and verified by clean-path runs on two more machines:

- **Lenovo IdeaPad 3 15IAU7** (MT 82RK, Win 11 build 26200, GPT), 2026-10-02. Motivating failure. A factory-provided partition ended exactly 1 MiB past the disk-end reserve. Under v46 patch 1 the clamp makes the plan valid on the same layout; the second full-update run reached `DEDICATED`.
- **Dell Latitude 3540** (Win 11 build 26300, PM9B1 NVMe, GPT), 2026-10-02 14:48–14:53. Clean-path verification.
- **HP EliteBook 6 G1i 16"** (MT SBKP, Core Ultra 7 255U, Win 11 26300), 2026-10-02 14:57–15:01. Clean-path verification.

The v46 patch 2 changes were exercised on:

- **HP EliteBook 8 G1i 16"** (MT SBKP, Core Ultra 5 235U, Win 11 26300), 2026-10-02 15:22–15:26. Clean destructive rebuild; all three build-drift log lines fired on the full-update run and the two upstream lines fired on the fast-path run.

The v47 non-destructive paths were field-verified on:

- **ASUS PRIME H510M-D** (i5-11400, Win11 26300, GPT), 2026-10-03 02:21–02:24. First v47 run on physical hardware. Three-run sequence: full update triggered by the v46→v47 DSI mismatch; source selection chose the registered image (no hash-validated LKG present); the strip stage found zero third-party drivers and was a no-op; ResetBase ran; the export produced a 756.72 MiB WIM; `Find-SuitableRecoveryPartition` accepted the existing type-coded recovery partition and no partition work occurred; the pre-`/disable` race detector fired at the Step 5 site and confirmed the source was unchanged; `reagentc /disable` exit 0; WIM deployed with SHA256 verified; `reagentc /setreimage` exit 0; `reagentc /enable` exit 0; `DeployedWinREMetadata: 10.0.26100.9545|9545` recorded; `Operating mode: DEDICATED`. Two subsequent fast-path runs on the same machine confirmed the metadata-based drift detector: `Registered WinRE metadata: 10.0.26100.9545|9545; last deployed: 10.0.26100.9545|9545` — the anchor matched, `$registeredSourceChanged` stayed false, `$needInject` stayed false, no partition replacement, no WIM mount and no registration change. Runtime dominated by the driver-manifest fetch and Windows CIM/PnP enumeration, which together account for the ~13-second span between the `System:` and `VMD hardware present:` log lines. The v23 harness returned `Passed 16, failed 0, skipped 0 (of 16)` on the same machine.

The v48 intervening-anchor path was field-verified on:

- **AMD Ryzen 7 5825U (AB8139 LX15PRO, Win 11 build 26300), 2026-10-06 07:52:39–08:06:53.** First v48 full-update run on physical hardware, and the first field validation of the intervening-anchor path on the exact `C: | D: | Recovery` layout that motivated it. The anchor shrank by 200 MiB, the recovery partition was recreated at the planned offset, and the whole-layout assertion passed against the shrunk anchor. `Operating mode: DEDICATED`.

**Historical v47 and v48 coverage.** The v47 ASUS run reused the existing partition. The v48 field run exercised the successful intervening-anchor path. See [testing](testing.md#v50-patch-5-validation) for subsequent evidence and remaining gaps.

**Coverage since v49.** See the [changelog](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/CHANGELOG.md) and [post-release field results](testing.md#field-results-after-release) for dated observations and limits.

- **Source-ownership classification.** Exercised on physical hardware in its `Foreign-No-Drivers` branch (repeatedly, across the v49 development cycle) and in its `Foreign-With-Drivers` preserve branch on a real machine carrying a third-party driver (ASUS Zenbook 14 UX3405MA, 2026-10-09 — the machine preserved the source, recorded `ForeignSourceAcceptedHash`, and took the fast path on the subsequent run). The four-class test plan is documented in [testing.md](testing.md).
- **Never-downgrade storage-driver check.** Has never fired in the field: a machine whose manifest or OEM pack resolves a driver older than what is already present in the mounted image is the case the check exists for, and no such machine has been exercised.
- **Pre-deployment storage-applicability gate.** The October 2026 Hyper-V trial caught a false rejection before partition replacement. See [the VM record](testing.md#recorded-hyper-v-validation) for the VMBUS fix and recovery boot.
- **Native-boot VHDX fail-closed gate.** Has not been exercised on a VHDX-boot host.

The ASUS PRIME H510M-D exercised Backup on 2026-10-11, with verified image copies, sidecars and exit 0. The later [patch 5 validation](testing.md#v50-patch-5-validation) includes a matching-image Restore and automatic SYSTEM Repair after a forced stop in Hyper-V. Those results do not exercise a failed live Restore or all interruption points.

The BitLocker failure is instructive because it was invisible to each function in isolation. `Test-BitLockerProtected` was correctly implementing the tri-state contract for the state it observed (`ProtectionStatus=Off`). `Suspend-BitLockerForWinRE` was correctly taking the "already off, no suspension needed" branch. `New-Partition` was correctly creating a partition. `Set-RecoveryPartitionAttributes` was correctly applying the recovery type GUID. Each function did exactly what it was written to do. The bug was in the composition: the two BitLocker functions queried a subset of the protection state that was insufficient evidence for the decision the downstream code made with the answer.

**The shared shape.** All of the documented failures have one property in common: each function or check was individually correct, and each was answering a question that was not the question the downstream code needed answered.

- `Test-BitLockerProtected` asked whether C: had active protection when the manager needed to establish whether the actual recovery target was decrypted.
- The state-write gate asked "did the pipeline complete?" when the loop-breaker needed to know "did the enable step succeed?".
- The startup gate asked "is C: in a state that blocks enable-only work?" when the answer to that question was irrelevant to enable-only work.
- The `DesiredStateId` asked "has the hardware identity changed?" when the driver set could change without the identity changing.
- Retrying partition creation did not establish that the new recovery volume was decrypted.
- The VMD presence check asked "did the enumeration return any devices?" when the downstream decision needed the answer to "does this machine have VMD hardware?".
- The pre-v44-patch-7 classifier and fast-path count asked "does this partition look like a recovery partition?" when the downstream decision needed the answer to "is this partition authorized to be treated as the authoritative recovery partition?".
- The pre-v45-patch-1 C: free-space check asked "did the volume query succeed?" when the downstream decision needed the answer to "is C: safe to shrink?".
- The pre-v46 plan asked "where does the last relevant partition end?" when the downstream alignment step needed the answer to "where does the last relevant partition end, bounded by the disk-end reserve?".
- The pre-v46-patch-2 destructive sequence asked "does the layout assertion pass?" and "does the plan look valid?" when the downstream deletion loop needed the answers to "which partition is the active WinRE route?" and "can the OS partition be resolved?".
- The pre-v47 seed selection asked "which image is currently registered?" when the downstream injection needed the answer to "what is the clean baseline the current recipe should be applied to?".
- The pre-v49 driver-selection pipeline relied on manifest patterns. The additional applicability check compares the candidate's INF entries with the observed storage controllers.
- The pre-v49 strip-and-reinject policy asked "is every source to be normalized by the current recipe?" when the downstream deployment needed the answer to "is this source one the manager is authorized to normalize, or one a vendor populated and the manager should leave alone?". The v49 source-ownership classification closes this by asking the second question directly, on the mounted source, before the strip stage runs.

The corrective pattern is the same in every case: move the check from the state that is easy to query to the state that actually matters, and record enough about the deployment's inputs that a divergence from the last known good state will be detected rather than assumed absent. That pattern is what the invariants in this document exist to enforce.

The v49 patch 2 fail-closed corrections are a related but distinct pattern. The shared shape above is about asking the right question; the fail-open class is about a query that failed being read as an answer. The corrective pattern there is the same principle stated as a rule rather than as an example: every safety check either positively confirms the safe state or refuses. A query that could not complete is not a query that returned a safe answer, and the guards must be written so that the two cannot be confused. See "The fail-closed principle (v49 patch 2)" above for the four corrected sites.

## Related documents

- [State and idempotency](state-and-idempotency.md) — state, pending operations, checkpoint recovery, retry policy and offline checks.
- [recovery-partition.md](recovery-partition.md) — the partition lifecycle in depth, including the v49 native-boot VHDX fail-closed gate.
- [driver-injection.md](driver-injection.md) — injection and the success gate, including the v49 source-ownership classification, the never-downgrade storage-driver check, and the pre-deployment storage-applicability gate.
- [exit-codes.md](exit-codes.md) — every exit path, including the v49 VHDX gate's refusal and the v49 applicability gate's refusal as exit-code-2 cases.
- [deployment.md](deployment.md) — the deployment-time translation of the four invariants, the v49 migration, and the temporary resume task's operational guidance.
