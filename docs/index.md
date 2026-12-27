---
title: "Repair Windows Recovery Environment (WinRE) on Windows 10 and 11"
description: "Fix missing winre.wim, disabled Windows RE and recovery partition space problems. Check your PC, preview a repair or plan a managed rollout."
---

# Repair Windows Recovery Environment

**WinRE Manager** checks and repairs the recovery tools on a running Windows 10 or 11 x64 PC. [Windows RE (WinRE)](https://support.microsoft.com/en-us/windows/experience/backup-recovery/windows-recovery-environment) provides Startup Repair and Reset this PC through Advanced startup.

[Download v50 patch 5](https://github.com/ArthurJDurand/WinRE-Manager/archive/refs/tags/v50.5.zip) · [Check my PC](#check-my-pc) · [Deploy to a fleet](deployment.md)

## Find your symptom

| What went wrong? | First check |
|---|---|
| **Reset this PC** says “Could not find the recovery environment” | [Check whether WinRE is disabled or missing](troubleshooting.md#the-machine-has-no-recovery-partition-and-winre-is-disabled) |
| **“The Windows RE image was not found”** or missing `winre.wim` | [Check the registered location and image](troubleshooting.md#the-source-selection-helper-could-not-use-a-source-v47-patch-2) |
| **`reagentc /enable` fails** or `reagentc /info` still reports Disabled | [Check registration](troubleshooting.md#reagentc-enable-keeps-failing-on-the-enable-only-path) or [BitLocker on the target](troubleshooting.md#target-recovery-partition-could-not-be-made-unencrypted) |
| **Windows Update error 0x80070643** on a recovery update such as the former KB5034441 | [Check recovery partition space](recovery-partition.md#two-thresholds). Confirm the failed update first. Other updates can show the same code. |
| **Startup Repair cannot see the SSD** or the keyboard and touchpad fail in recovery | [Check storage, Intel VMD and OEM drivers](driver-injection.md) |
| **Repair stopped or the PC restarted during repair** | [Check the pending operation](troubleshooting.md#a-pending-deployment-needs-review-v50-patch-5). Keep the saved recovery files. |
| **Windows will not start** | Use [Microsoft’s recovery options](https://support.microsoft.com/en-us/windows/experience/backup-recovery/recovery-options-in-windows) from another device. This tool runs inside Windows. |

[More errors and log messages](troubleshooting.md) · [How to read the log](troubleshooting.md#how-to-read-the-log)

## Check my PC

1. [Download the release ZIP](https://github.com/ArthurJDurand/WinRE-Manager/archive/refs/tags/v50.5.zip), right-click it and select **Extract All**. Open the extracted folder, then **scripts**. Double-click **WinRE-Manager.cmd**.
2. Press **2** to open the test harness. Approve the Windows administrator prompt if you trust the source. In the new menu, type **1** and press **Enter** for **System diagnostic**. [Read the results](testing.md).
3. Press **Enter** to return to the test menu. Type **Q**, press **Enter** and answer any cleanup prompt. In the original menu, press **3** to preview Repair. The preview leaves recovery settings unchanged. It cannot predict every disk change.

> **Before live repair**, back up your files and save your BitLocker recovery key off the PC. Repair may resize partitions and delete eligible recovery partitions of 2 GiB or less on other internal disks, even during a fast run. [Review the safety steps and backup instructions](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/README.md#before-you-run-a-live-repair).

If repair is needed and the checks are clear, use **1** in the main menu to back up the current image if available. Use **7** and type **RUN** to start live repair. Leave the PC powered on. Use **4** to read the log afterward.

## Read the repair result

[![Repair code 0 means check the result, 1 means restart and verify, 2 means read the warning, and 3 means stop and investigate.](assets/repair-results.svg)](assets/repair-results.svg)

The summary explains the action taken. **PRESERVED-DEDICATED** means the manager kept the existing image on a dedicated recovery partition. **OS-FALLBACK** means recovery is on the Windows volume and still needs attention. See [all exit codes](exit-codes.md) and [interrupted repairs](troubleshooting.md#a-pending-deployment-needs-review-v50-patch-5).

## For IT teams and contributors

| Task | Guide |
|---|---|
| Pilot a rollout, schedule as SYSTEM or deploy with Intune or RMM | [Deployment](deployment.md) · [Exit codes](exit-codes.md) |
| Host your own manifest, driver maps and base images | [Self-hosting](self-hosting.md) · [Driver injection](driver-injection.md) |
| Review partition sizing, image preservation and recovery after interruption | [Recovery partition](recovery-partition.md) · [Architecture](architecture.md) |
| Understand repeat runs, a deferred repair or a scheduled retry | [State and idempotency](state-and-idempotency.md) |
| Reproduce the isolated tests and review the ten-PC and Hyper-V evidence | [Run the tests](testing.md#run-the-isolated-tests) · [Validation record](testing.md#v50-patch-5-validation) |

[Release notes](https://github.com/ArthurJDurand/WinRE-Manager/releases/tag/v50.5) · [Source and requirements](https://github.com/ArthurJDurand/WinRE-Manager#requirements) · [Contributing](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/CONTRIBUTING.md) · [Ask a question](https://github.com/ArthurJDurand/WinRE-Manager/discussions) · [Report a security issue privately](https://github.com/ArthurJDurand/WinRE-Manager/security/advisories/new)
