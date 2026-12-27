---
title: "WinRE Manager exit codes 0, 1, 2 and 3"
description: "Interpret a WinRE Manager Repair, Backup or Restore result. Check Windows RE registration, handle pending deployments and decide when to restart or retry."
---

# Exit codes

Start with the action you ran and the last run in `C:\ProgramData\OEM\Logs\WinRE-Manager.log`. Read **Decision**, **Why** and **Next action** if the summary is available. If the run stopped early, look for the first failure in that run.

## The four codes

[![Live Repair results. Verify success, restart for 1, read warning 2 or stop and investigate fatal 3.](assets/repair-results.svg)](assets/repair-results.svg)

These are the process results from `scripts\WinRE.ps1`. The separate diagnostic script `Test-WinRE.ps1 -NonInteractive` uses `1` for a failed check.

| Code | Name | What to do |
|---|---|---|
| `0` | `EXIT_SUCCESS` | Check what completed. A preview, backup or matching Restore can succeed while Windows RE is disabled. |
| `1` | `EXIT_REBOOT_REQUIRED` | Restart at a suitable time, then verify registration. If a [deployment is pending](#pending-deployments-v50-patch-5), check that Repair finishes. |
| `2` | `EXIT_WARNING` | Read the reason. Work may have been deferred, a change may need attention, or the main operation may have succeeded with a warning. |
| `3` | `EXIT_FATAL` | Stop automated retries. Preserve recovery files and investigate the failing step and current registration before making changes. |

To check Windows RE (WinRE), open **Terminal or PowerShell as administrator** and run `reagentc /info`. Look for **Windows RE status** and **Windows RE location**. If the status is missing or the location is unexpected, see [troubleshooting](troubleshooting.md). Even an enabled registration needs a separate boot test to establish that the recovery tools start and can see the OS disk.

## Priority

Each branch returns its own result. A pending reboot can return `1` despite earlier warnings. A verified deployment can return `2` if a warning flag was set, for example when saving a last-known-good copy failed. Individual `WARN` lines do not always set that flag. A successful pending-reboot repair can even show `SUCCESS` in the summary and return `2`.

For automation, capture the process exit code and keep the log for context. A crash or forced termination can leave no final summary and a code outside this list.

## When each code is returned

### `EXIT_SUCCESS` (0)

| Action | What succeeded |
|---|---|
| Repair (default) | The current image and dedicated layout passed the fast-path checks, an enable operation succeeded, or the manager verified a dedicated deployment and its saved state. |
| `-Action Backup` | The manager copied `winre.wim`, verified its SHA-256 hash and wrote `backup.json`. Keep the destination path in case the backup catalogue could not be updated. |
| `-Action Restore` | The manager replaced the image at the registered location and re-enabled WinRE, **or** the existing image already matched the backup. A match leaves registration and enablement unchanged. Run Repair to check the layout or enable WinRE. |
| `-DryRun` | The preview completed. No repair, backup or restore is confirmed. For example, Backup previews the destination before the live free-space check. |

A successful Repair can report `PRESERVED-DEDICATED`. The manager kept the original image bytes and accepted the dedicated location. It records an accepted foreign hash in `ForeignSourceAcceptedHash` separately from its own `CurrentImageHash`.

### `EXIT_REBOOT_REQUIRED` (1)

The manager could not confirm that WinRE was enabled. One common cause is a successful `reagentc /enable` command followed by a status check that still does not show `Enabled`. The records left behind depend on the action.

| Where the run stopped | What to check after restarting |
|---|---|
| Enable-only Repair or its retry | Check `PendingReboot` and the [registration retry counter](#exit-codes-on-the-pending-reboot-path) in `winre_state.json`. |
| Dedicated deployment | The journal remains at `Registered` with the protected WIM. Let Repair verify the result before treating the deployment as complete. |
| Restore after replacing the WIM | Restore invalidates the old deployment state. This result alone creates no pending deployment and does not request retention of the resume task. Check `reagentc /info` and run Repair if needed. |

A restart is a chance to complete registration. Always check the outcome before scheduling another restart.

### `EXIT_WARNING` (2)

Start with the reason in the log. These common cases require different responses.

| Reason or stage | What to check |
|---|---|
| Another instance is running | Wait for it to finish. If no instance is active, check access to `C:\ProgramData\OEM\Logs\WinREManager.lock`. Live runs treat an I/O exception while opening the lock as contention. |
| Setup, Audit Mode or OOBE | Finish Windows setup before live Repair or Restore. Backup runs before this check. |
| Unsupported architecture or native-boot VHD/VHDX | Repair requires x64 and a supported disk layout, including during preview. An unresolved disk query or a file-backed OS disk with a visible physical host disk can stop Repair. A VM using a virtual disk does not by itself trigger this refusal. |
| Driver manifest unavailable | A changed `LocalInputsId` prevents reuse of stale inputs. With usable saved state, some local checks and repairs can proceed with a warning. Full servicing waits for the manifest. This offline mode is independent of where WinRE is stored. |
| Intel VMD detection indeterminate | Resolve the device query failure before relying on driver selection. |
| Workspace or staging space unavailable | Check the selected workspace and free space on the OS volume. Staging a new independent WIM requires its size plus 32 MiB. |
| Base copy, driver inventory, strip or injection failed | Review the source hash, DISM output and first failing driver operation. The manager rejects the affected servicing candidate before deploying it. |
| `Storage applicability: Applicable=False` | Compare the present controllers' hardware and compatible IDs with the INFs in the **candidate image**. Check the driver pack and ID parsing. A [Hyper-V test](testing.md#recorded-hyper-v-validation) caught a VMBUS parsing issue here before partition changes. |
| Foreign image with drivers or a driver downgrade detected | The manager preserves the original image. It can still move the WIM to a dedicated partition. Check the final mode, registration and any pending work. |
| Enable-only target preparation or `reagentc /enable` failed | Check the target and the [enable-failure counter](#exit-codes-on-the-pending-reboot-path). A failed `/setreimage` during enable-only Repair can instead lead to a full deployment. |
| Backup has no registered source or cannot locate the WIM | Check the registered location. No backup was made. |
| Backup metadata write failed | The verified WIM is usable even though `backup.json` could not be written. Retain its path and investigate the [destination](troubleshooting.md#the-backup-action-failed-v49). |
| Restore refused before replacement | Check `-BackupPath`, the registered target, and the status query. Replacing an image on the OS volume requires confirmation that the volume is fully decrypted. |
| Restore replaced the WIM but could not enable it | The new bytes may already be in place. Check registration and the temporary task before running Repair. |

Both Backup and Restore also return `2` if a valid pending deployment owns the recovery material, including during preview. Resolve the [pending deployment](#pending-deployments-v50-patch-5) first.

### `EXIT_FATAL` (3)

A fatal result can occur before any repair or after a change. Check the point of failure.

- **Startup.** All actions require elevation, including previews. A live Repair or Restore needs the exclusive lock. Backup can continue after a lock setup error other than contention. Unsafe resume staging with an existing task that cannot be confirmed safe can stop a live run.
- **Repair.** Examples include an [indeterminate WinRE status](troubleshooting.md#the-step-5-deployment-refused-because-the-winre-status-was-indeterminate-v50-patch-4) at the initial decision, no usable saved identity when the manifest is unavailable, an exhausted retry counter, and failure to acquire or export a required WIM.
- **Backup.** The source could not be hashed, the destination drive letter did not resolve, known free space fell below the WIM size plus 100 MiB, or directory creation, copying or hash verification failed. When free space is unknown, the manager may still attempt the copy.
- **Restore.** An unreadable backup, a mismatch with its recorded hash, drive-letter or target preparation failure, an unsafe workspace, or failure to disable WinRE and confirm that change can stop Restore. A failed WIM replacement or a subsequent `reagentc /setreimage` failure also returns `3`.
- **Pending work.** An unreadable, untrusted or invalid journal, a missing candidate or a hash mismatch can stop any action, even a preview. Check the [deployment decision](#pending-deployments-v50-patch-5) before attempting recovery.

After a failed Restore replacement, the manager compares the target hashes from before and after the attempt. It keeps the prior state, checkpoint and partition deferral marker only when it can prove the bytes are unchanged. Otherwise it attempts to clear those records and requests retention of the resume task. A failed attempt to re-enable a previously enabled route also requests retention. After a successful replacement the old records are invalidated even if registration later fails.

## Pending deployments (v50 patch 5)

**Keep the journal and protected image together.** They let Repair inspect an interrupted deployment before starting fresh work. Under `C:\ProgramData\OEM\WinRE-Manager` the journal is `pending-deployment.json` and the independent image is `PendingDeployment\pending.wim`. If the image exists without a journal, preserve it for investigation. The manager refuses to overwrite an unclaimed image that differs from the proposed candidate.

The journal records progress through `Prepared`, `MutationStarted`, `Copied`, `Registered` and `Verified`. A phase describes the last recorded step. Check the live partition layout, registration and image before drawing conclusions about rollback. Restoring a file cannot undo a partition deletion.

| Decision | Code and meaning |
|---|---|
| `DEPLOYMENT VERIFIED` | `0` or `2`. The manager confirmed the enabled dedicated location, expected WIM hash, capacity, partition attributes and saved state. It retired the journal. A warning can still flag follow-up work such as cleanup. |
| `PENDING DEPLOYMENT` | `0` can describe a preview. `1` means enablement still needs confirmation. For `2` or `3`, look for `Pending deployment stopped` and the checks below. |
| `SOURCE CHANGED` | `2` when Repair detects a different readable registered image before proceeding. `3` if the failure handler finds that a different image became registered during deployment. Review both images before retrying. |
| `DEFERRED` or `RETRY BACKOFF` | `2` if the attempt began in `Prepared` or the previous enabled location and WIM hash still verify. Otherwise `3`. A failed geometry restoration makes a partition deferral fatal. |
| `DEGRADED FALLBACK` | `2`. The manager verified a temporary `OS-FALLBACK` registration, image and saved state. The journal remains at `Registered` and the candidate stays protected for dedicated repair. |
| `PERSISTENCE FAILURE` | `3`. The new registration and expected image verify, but saving the result or completing cleanup failed. Keep the verified location and recovery material. Investigate the specific persistence error. |

For other caught deployment failures, the manager checks the previous route and may try to restore it when the original bytes still verify. It returns `2` only if geometry restoration has not failed and either the **current** phase is still `Prepared` or the old enabled location and hash verify. Otherwise it returns `3`. An indeterminate status at entry or during the initial verification is a direct fatal refusal. A later failure during the switch can instead enter the recovery checks.

**OS fallback is a last resort.** It requires actual dedicated creation failure, no reported geometry restoration failure, a fully decrypted OS volume and no verified previous route or readable enabled image to retain. The current status must be known and an enabled location must resolve safely. A planning refusal or shrink deferral does not authorize the switch. Investigate the [partition failure](recovery-partition.md) before retrying.

**Retry timing.** On a typical installation, `C:\Recovery\OEM\winre_partition_deferred.json` records the reason. A `Capacity` marker prompts a fresh assessment on the next eligible attempt. A matching `Execution` marker can delay another attempt if `RetryAfterUtc` is in the future and no more than an hour away. Repair can complete an already verified dedicated route before checking this delay. The marker may be missing if writing it failed. See the [partition deferral rules](state-and-idempotency.md#partition-deferral-sidecar).

## What the codes do not tell you

- **Which disks changed.** Even a fast-path run can clear stale counters or clean up eligible recovery partitions on other disks. Check the cleanup log. The manager skips the other-disk sweep when VM detection is positive or inconclusive.
- **Whether a temporary task exists.** Live Repair and Restore try to register `WinRE Manager - Resume` when staging is available. Pending work, certain Restore failures and interruptions can leave it registered. The task runs **Repair** as SYSTEM. It will not repeat a Restore from the backup path. Check its actual status and last run before relying on it.
- **Whether the recovery tools boot.** Registration, saved state and matching hashes each answer a different question. See the [validation guide](testing.md) for the distinction between checks and boot evidence.

## Exit codes on the pending-reboot path

The `PendingReboot` flag in `C:\Recovery\OEM\winre_state.json` is separate from the deployment journal. This retry path applies when the saved `DesiredStateId` matches and the **current** dedicated layout is suitable. Repair resolves the partition and folder from the current registration. It does not blindly use saved disk numbers.

1. If WinRE already reports `Enabled`, Repair continues its normal checks.
2. Otherwise, if `RepairAttempts` already records three tries, Repair stops with `3` before attempting a fourth. It does not write a fourth failure.
3. If the dedicated target cannot be prepared, Repair returns `2` before recording another attempt.
4. A confirmed enable clears the pending flag and resets the retry count. The result is `0`, or `2` if a warning flag is set.
5. If the retry still fails to confirm enablement, Repair records the attempt, keeps `PendingReboot` set and returns `1`. Read the detailed error before scheduling another reboot.

**Enable-only Repair has a separate counter.** Target preparation failure or a `failed` or `bitlocker` enable result increments `EnableFailureAttempts` and returns `2`. After three recorded failures, the next eligible live run stops with `3` if the layout is still suitable, WinRE is still disabled and the last result is still a failure. Investigate the cause before resetting any state.

## Exit codes and orchestration

Run one live action per machine. Capture the result immediately from the PowerShell process that ran the script. This example previews Repair from an elevated shell in the repository root.

```powershell
powershell.exe -NoProfile -NonInteractive -File .\scripts\WinRE.ps1 -DryRun
$code = $LASTEXITCODE
```

Record the machine, action, preview flag, exit code and log reason. Keep previews separate from live deployment results. For `1`, plan a restart and verify the next result. For `2`, retry only when the cause permits it. For `3` or an unexpected process result, pause automatic retries and investigate.

If a run was interrupted, check `reagentc /info`, the [pending record](troubleshooting.md#a-pending-deployment-needs-review-v50-patch-5) and the [temporary task](troubleshooting.md#the-temporary-resume-task-is-still-registered-v49). A boot trigger and a one-hour trigger provide opportunities to resume. Neither guarantees registration, execution or recovery. Keep the protected files and task in place while investigating.

## Related documents

- [Troubleshooting](troubleshooting.md) and [deployment](deployment.md) cover common failures and fleet rollout.
- [Architecture](architecture.md) and [state and idempotency](state-and-idempotency.md) explain how Repair chooses its next action.
- [Recovery partitions](recovery-partition.md) and [driver injection](driver-injection.md) explain layout and image checks.
