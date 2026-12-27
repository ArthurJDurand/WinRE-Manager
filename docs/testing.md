---
title: "WinRE Manager diagnostics, test results and Windows recovery boot checks"
description: "Check Windows RE, read diagnostic results, repeat the PowerShell tests and review evidence from ten PCs and Hyper-V recovery tests."
---

# Testing

**Checking your PC?** After extracting the [release ZIP](https://github.com/ArthurJDurand/WinRE-Manager/releases/latest), open `scripts\WinRE-Manager.cmd`, choose **2 — Test harness**, and approve the Windows administrator prompt. In the test window choose **1 — System diagnostic**. Press Enter to return to the test menu, **R** for results or **Q** to quit. This check leaves your recovery image, Windows RE registration, partitions and BitLocker settings unchanged.

Read the warnings even when all checks pass. A **PASS** means that particular check worked. A **SKIP** means it could not be assessed. Investigate a **FAIL** before running Repair. Only a recovery boot can confirm that the recovery environment starts and can see the Windows disk.

- [Run the diagnostic from PowerShell](#running-it) · [Menu](#the-menu) · [Interpret failures](#what-a-fail-means) · [Run log](#run-logging)
- [Run isolated tests](#run-the-isolated-tests) · [GitHub Actions results](https://github.com/ArthurJDurand/WinRE-Manager/actions/workflows/validate.yml)
- [v50 patch 5 evidence](#v50-patch-5-validation) · [Later field results](#field-results-after-release) · [Hyper-V recovery tests](#recorded-hyper-v-validation)

## When to run the harness

Run `Test-WinRE.ps1` in any of the following situations:

- **Before deploying to a machine you have not touched before.** Option 1 reports the current WinRE state and safety inputs; Option S compares deployment identity. Neither simulates the full Repair workflow or proves recovery boot.
- **Before a fleet rollout.** Check a representative machine for each vendor, model and disk layout. Pilot Repair on a small group and verify recovery boot before expanding deployment.
- **After a Windows update.** The [parser self-test](#the-parser-self-test) checks selected Windows command output and PowerShell properties for changes that could affect Repair.
- **When Repair reports an unfamiliar error.** Compare the observations with the [troubleshooting guide](troubleshooting.md) and the detailed Repair log.
- **When you are evaluating the project.** The diagnostic explains the recovery state and inputs the tool checks. Download/extraction options separately verify package acquisition using scratch files.

You can also launch `Test-WinRE.ps1` directly without elevation, but some queries need administrator privileges. It uses `C:\Temp\WinRETest` by default. If this folder already contains data, choose a separate empty scratch folder with `-TestDir`. Cleanup may remove that directory and an empty parent named `Temp`. The separate log at `%TEMP%\WinRE-TestHarness.log` is replaced on each run. Save a copy before starting another test.

## What the harness is

The **v40** test harness checks live Windows settings, inspects storage controllers and tests driver downloads. The system diagnostic queries the online driver manifest. **Option S** compares the stored deployment identifier with current inputs. Neither option predicts every Repair decision. See [how the harness differs from production](#differences-from-production) and the [version history](#harness-version-history).

## Running it

From the extracted repository folder, run just one command at a time. The interactive menu lets you run the diagnostic alone. `-NonInteractive` also starts downloads and extraction.

```powershell
# Interactive
.\scripts\Test-WinRE.ps1

# System diagnostic followed by the relevant download and extraction tests
.\scripts\Test-WinRE.ps1 -NonInteractive

# Do not offer to delete the working directory on exit
.\scripts\Test-WinRE.ps1 -Keep

# Custom working directory
.\scripts\Test-WinRE.ps1 -TestDir D:\WinRETest
```

Downloads and extractions use the test directory. Install 7-Zip before running extraction tests.

**Cleanup guard.** If the test directory was already populated, the harness refuses to delete it on exit. Extraction can still replace files in its own subdirectories. Use a dedicated, empty location. The default cleanup removes test files unless you choose to keep them.

After removing its test directory, the harness also checks the parent directory. It attempts to remove that parent only if its name is `Temp`, it is empty and it is not a drive root.

Press Enter at the interactive cleanup prompt to delete the temporary files. Answer **n** or launch with `-Keep` to retain them.

## Output style

The diagnostic uses colours to highlight warnings and checks. The labels and text also explain the result. Use the [summary](#result-states) to see how many checks ran, passed, failed or were skipped.

### Run logging

Every `Say`, `Rule`, `Write-Diag`, `Write-KV`, and `Write-WarningBanner` call, and every `Record` call, appends a line to `%TEMP%\WinRE-TestHarness.log` in addition to its console output. The log is overwritten at the start of each run and its path is announced at startup.

The log lives under `%TEMP%` rather than `$TestDir` because NonInteractive mode (and interactive mode with the default cleanup answer) deletes `$TestDir` at exit; a log inside `$TestDir` would be destroyed with it and would be unavailable for post-run triage. If `$env:TEMP` is not set, the log is not created; every logging call is a no-op and the harness continues without it.

Look for `[FAIL]` and the summary line in the log. Logs can include device identifiers and user paths. Redact those before sharing an excerpt.

### Colour-coded values

Diagnostic values are rendered with a colour that reflects their state:

- **Free space on Fixed volumes.** Red when the free space is below 5% **or** below 3 GB. Yellow when it is below 15% **or** below 20 GB. Green otherwise. The rules apply to Fixed volumes only; CD-ROM volumes render DarkGray and Removable volumes render Cyan, because their free space is not a deployment constraint.
- **PASS / FAIL / SKIP results.** Rendered in green, red, and dark gray respectively — in `Say` (via the `-Level` mapping), in the parser self-test's `[OK]` / `[FAIL]` / `[SKIP]` tags, and in `Show-Summary`'s per-result lines and totals.
- **BitLocker state on C:.** The `VolumeStatus` value is green when it reads `FullyDecrypted` and yellow for every other reported value; the `ProtectionStatus` value is green when it reads `On` and gray otherwise. When the state is hazardous (the four mid-operation `VolumeStatus` values with `ProtectionStatus` not `On`) or ambiguous (`FullyEncrypted` with `ProtectionStatus` not `On`), the diagnostic prints an additional warning block below the values, in yellow. The warning blocks are the field engineer's cue that production's OS-fallback route will defer on this machine.
- **OS volume free-space banner.** When the OS volume's free space falls into the Red or Yellow band, the harness draws a boxed warning banner above the disk tables. The Red banner's headline is `LOW DISK SPACE ON OS VOLUME`; the Yellow banner's headline is `OS VOLUME FREE SPACE IS LOW`. The banner body names the exact free/total figures and a short recommendation. The banner is yellow for the Yellow band and red for the Red band.
- **VMD hardware presence (v18; extended v28).** The line reads `VMD hardware present  True` or `VMD hardware present  False` on a successful enumeration, and `VMD presence  INDETERMINATE` with the enumeration error below it on a failed one. The indeterminate state renders in yellow. As of v28 the section is preceded by the storage-controller enumeration block, whose entries render Cyan for the friendly name, DarkGray for the InstanceId, and Gray for each ID.
- **Storage controllers (v28).** The block names the count of SCSIAdapter-class devices, then one sub-block per device with the friendly name, the InstanceId, and the union of `HardwareID`, `CompatibleID`, and the InstanceId prefix. The block is followed by the manifest's VMD patterns and the match verdict. When VMD is not present but SCSIAdapter-class devices are present, an additional advisory block renders in yellow and names the ASUS-incident shape: the applicability gate production v49 will run immediately before deployment is the last check before the WIM is written to the active route.
- **Option S verdict (v18).** DSI MATCH is green, DSI MISMATCH is yellow, and INDETERMINATE is yellow with a paragraph explaining that a live production run would defer rather than commit state.
- **Classifier verdict (v20).** `DEDICATED` is green, `OS-FALLBACK` is yellow, `RECOVERY-ON-SECONDARY` is yellow, `LABEL-ONLY` is yellow, and `UNEXPECTED` is red. The `LABEL-ONLY` colouring matches `OS-FALLBACK` and `RECOVERY-ON-SECONDARY` because the machine is not in a fatal state — production will simply take the full-update path on the next run rather than the fast path — but it is not the healthy DEDICATED state either.

### Tables

The **All disks**, **All partitions**, **All volumes**, and **Recovery partitions** sections of Option 1 render as aligned tables with fixed column headers. Each row is colour-coded by relevance: the OS partition and OS disk stand out in White, the reagentc-registered recovery partition stands out in Cyan, and other rows render Gray. Recovery-partition rows are further colour-coded green when the partition is both type-coded and on the OS disk, yellow when type-coded but on a secondary disk, and red when it is not type-coded at all.

The remaining sections — hardware, reagentc raw output, WinRE parsed state, OS partition / OS disk, OS partition supported sizes, bucket sizing preview, Build numbers, Windows Setup state, BitLocker on C:, target recovery partition state, VMD hardware presence (with the v28 storage-controller block), and the parser self-test — render as aligned key/value pairs or as free-form diagnostic lines. The parser self-test in particular is line-per-check: one `[OK]` / `[FAIL]` / `[SKIP]` line per check, with the state tag colour-coded.

### `Write-Diag` and `Write-KV`

Diagnostic output in Option 1 and its sub-sections uses two helpers:

- **`Write-Diag`** — writes a single line, with an optional `-Color` parameter. The caller chooses the colour; the function does not infer a colour from a severity level. Used for free-form diagnostic text and section headers.
- **`Write-KV`** — writes an aligned key/value pair, with a `-KeyWidth` (default 22) and a `-ValueColor`. The key column renders DarkGray, the value column takes the caller's colour. As of v18, a key at or past `$KeyWidth` gets a separating space before its value rather than being rendered flush against it.

These replace direct `Say` calls in the diagnostic output. Download and extraction tests, the menu, and top-level banners continue to use `Say` and `Rule`.

`Say` colour-codes by `-Level`: `INFO` Gray, `WARN` Yellow, `ERROR` / `FATAL` Red, `PASS` / `OK` Green, `FAIL` Red, `SKIP` DarkGray, `HEAD` Cyan.

## The menu

```
  1. System diagnostic (read-only info gathering)
  2. Driver manifest fetch
  3. OEM maps fetch + resolve (Dell, HP, Lenovo)
  4. GitHub base WIM - Win10 (download + extract + build check)
  5. GitHub base WIM - Win11 (download + extract + build check)
  6. HP WinPE pack (download + extract)
  7. Dell WinPE pack (prompts for OS)
  8. Lenovo WinPE pack (prompts for MT)
  9. VMD drivers (per manifest, filtered for this machine)
  S. State file parity check (production DSI vs on-disk state file)
  A. All relevant for this machine
  B. All of the above
  R. Print results summary
  Q. Quit
```

The menu renders the shortcut letter in colour, defaulting to Cyan. The state-file parity check (`S`) renders in Magenta, the aggregate runs (`A`, `B`) in Green, the summary (`R`) in Yellow, and quit (`Q`) in Red. The colour choice is a visual hint, not a semantic change to the option.

### Option 1 — System diagnostic

Read-only information gathering. Dumps:

- Hardware: manufacturer, model, product name/version, baseboard, CPU, OS build, Intel generation, architecture token. As of v27, the architecture line renders with a red banner when the value is anything other than `x64`.
- Raw `reagentc /info` output and the parsed status/location.
- The WinRE classifier verdict: `DEDICATED`, `OS-FALLBACK`, `RECOVERY-ON-SECONDARY`, `LABEL-ONLY`, or `UNEXPECTED`. As of v20 this mirrors the v44 patch 7 cycle's rule: only a **type-coded** recovery partition on the OS disk reaches `DEDICATED`. A label-only match on the OS disk gets its own `LABEL-ONLY` verdict.
- OS partition and OS disk.
- All disks with `BootFromDisk`, `IsSystem`, `IsBoot`.
- All partitions with size, drive letter, label, GPT type, MBR type, and boot/system/active flags.
- All volumes with file system, free space, label, and health.
- Recovery partitions per `Get-RecoveryPartitions`, with `isTyped`, `isLabel`, and `onOsDisk` annotations.
- The OS partition's `SizeMin`, `SizeMax`, shrinkable bytes, extendable bytes, and `S == M` status.
- The bucket sizing preview: for the active WIM's size, what bucket the production script would compute.
- **The Plan adjacency preview (v26):** a read-only check that mirrors the geometric and partition-identity subset of production's `Get-PartitionPlan` rejection checks against the current layout. On a clean layout it reports that production would not reject the layout on the checks evaluated; on a separated-recovery or oversized-recovery layout it prints the enriched rejection reason(s). The preview does not compute a bucket size or a planned extent, so the planned-extent rejections are not evaluated. As of v27 the preview also mirrors v48's intervening-anchor handling and reports either acceptance with the anchor identity or rejection with the specific anchor failure.
- **The Build numbers block (v22):** the registered WinRE version (from `reagentc /info`), the active WIM build (from `Get-WindowsImage` on the registered WIM), and the backup WIM build (from `Get-WindowsImage` on `C:\Recovery\WindowsRE\winre.wim`, or `(none present)` when the file is absent).
- The Windows Setup state (`ImageState`), with a warning when the value is present and is not `IMAGE_STATE_COMPLETE`.
- BitLocker protection, conversion state, method and encryption percentage for C:. Additional warnings are explained below.
- The BitLocker status of the registered volume, if the harness can resolve it. The volume selected by Repair can differ.
- VMD hardware presence per manifest (fail-closed as of v18: an enumeration error reports `INDETERMINATE`). As of v28 the section is preceded by the storage-controller enumeration block described below.
- **The Non-OS sweep suppression preview (v36):** a read-only preview of production v50 patch 2's `Remove-StrayRecoveryPartitions` decision. The section reports the hypervisor-detection verdict (`guest`, `physical`, or `indeterminate`) by calling the harness's mirror of `Test-RunningInVirtualMachine`, and lists every non-OS recovery partition with its disposition under the sweep's deletion rules (`WOULD DELETE` / `WOULD PRESERVE` / `WOULD SKIP`, with a one-line reason). On a machine whose detection is `guest` or `indeterminate`, the sweep is suppressed by production and the dispositions are shown for reference. As of v37 the mirror includes the empty-metadata fail-closed guard, so a machine whose `Win32_ComputerSystem` returns empty or whitespace-only Manufacturer and Model fields is correctly reported as `indeterminate` rather than `physical`.

Then it runs the parser self-test (below).

#### BitLocker (C:) warnings (v12, updated in v14)

The BitLocker section of the diagnostic distinguishes two categories of state on C: that are relevant to the OS-fallback route. Both produce a warning block, in yellow.

**Hazardous states.** When the section reports `ProtectionStatus` not `On` together with a `VolumeStatus` of `EncryptionInProgress`, `DecryptionInProgress`, `EncryptionPaused`, or `DecryptionPaused`, the harness prints:

```
  WARNING: ProtectionStatus=Off, VolumeStatus=EncryptionInProgress
           Device Encryption is actively encrypting or decrypting C:.
           Production refuses the OS-fallback path in this state.
           The enable-only and dedicated-partition paths are still
           available because they target the recovery partition.
```

**Ambiguous state.** When the section reports `ProtectionStatus` not `On` together with `VolumeStatus=FullyEncrypted`, the harness prints a distinct block:

```
  WARNING: ProtectionStatus=Off, VolumeStatus=FullyEncrypted
           This state is ambiguous: legitimate suspension, OR
           Device Encryption Waiting-for-Activation.
           Production refuses the OS-fallback path in this state.
```

Encryption of C: alone does not stop Repair from preparing a separate recovery partition. Repair checks the actual destination. If it is considering C: as a last resort, stricter conditions apply.

**Production fallback eligibility.** C: must be confirmed `FullyDecrypted` before production can use it for OS-fallback. `ProtectionStatus=On` does not make an encrypted volume eligible, and an empty or unrecognized conversion status is not proof of decryption.

The harness warning blocks above are narrower diagnostics, not a complete mirror of production's eligibility gate. They currently suppress these additional warnings when protection is `On`, and an unrecognized conversion status does not produce either block. Read the displayed `VolumeStatus`; absence of a warning does not authorize OS-fallback. Production checks the actual target again and refuses an indeterminate encryption state.

#### Target recovery partition state (v14)

The harness checks the currently registered volume. Repair chooses a target separately and can attempt in-place decryption of a dedicated recovery partition. It does not turn off BitLocker on C:.

These diagnostic messages describe the encryption check alone. Even a green classification cannot guarantee that Windows will enable or boot WinRE.

**Unmanaged by BitLocker.** The partition is not managed by BitLocker — this is the expected state for a properly-typed recovery partition. The block reads:

```
  Target recovery partition state
  ────────────────────────────────
  Registered partition  Disk <n> Part <m>
  Querying              manage-bde -status <letter or volume GUID>
  Classification        unmanaged by BitLocker (reagentc /enable will accept this)
```

**Fully decrypted.** BitLocker manages the partition, but it is currently unencrypted. Also acceptable.

```
  Target recovery partition state
  ────────────────────────────────
  Registered partition  Disk <n> Part <m>
  Querying              manage-bde -status <letter or volume GUID>
  Classification        fully decrypted (reagentc /enable will accept this)
```

**BitLocker-managed.** The partition is encrypted or conversion is in progress or paused. If Repair selects it, preparation may take longer or fail.

```
  Target recovery partition state
  ────────────────────────────────
  Registered partition  Disk <n> Part <m>
  Querying              manage-bde -status <letter or volume GUID>
  Conversion Status     <value>
  Classification        BitLocker-managed - production will decrypt in place
                  Expect up to 300s of additional runtime on the next run.
```

The 300 seconds refers to the default decryption polling limit. Other operations add to the total runtime.

**Could not parse.** `manage-bde -status` produced output the harness did not recognise. Production's helper retries the query at runtime.

```
  Target recovery partition state
  ────────────────────────────────
  Registered partition  Disk <n> Part <m>
  Querying              manage-bde -status <letter or volume GUID>
  Classification        could not parse manage-bde output
```

If the location cannot be resolved, the diagnostic reports the observed WinRE status. This can happen when WinRE is Disabled. It can also indicate an invalid or inaccessible location.

```
  Target recovery partition state
  ────────────────────────────────
  Could not resolve the WinRE location to a partition (status=<status>).
  If the plan is OS-fallback, production checks C: directly.
```

The harness uses the existing drive letter or, if there is none, the volume identifier. It does not assign a letter. If the partition was found but its volume could not be resolved, the diagnostic reports that separately.

The block is informational, not a PASS/FAIL/SKIP record. It does not appear in the summary.

#### Build numbers (v22)

The "Build numbers" section renders immediately after the bucket sizing preview and before the Windows Setup state. It reports three values side by side:

```
  Build numbers
  ─────────────
  Registered WinRE      10.0.26100.9545
  Active WIM build      26100
  Backup WIM build      26100  C:\Recovery\WindowsRE\winre.wim
```

- **Registered WinRE** is the value `reagentc /info` reports for `Windows RE Version`, extracted by the same regex the parser self-test verifies. When the line is absent (WinRE Disabled, or reagentc suppressed it), the value renders as `unknown (reagentc emitted no version line)`.
- **Active WIM build** is `Get-WindowsImage -ImagePath <registered WIM> -Index 1` `.Build`, where the registered WIM is resolved from the reagentc location. When the registered WIM cannot be read, the value renders as `unknown (active WIM not locatable)` in Gray.
- **Backup WIM build** is the same query against `C:\Recovery\WindowsRE\winre.wim`. When the file is not present — expected on a machine that has never run production — the value renders as `(none present at C:\Recovery\WindowsRE\winre.wim)` in Gray.

The three values are the harness's read-only mirror of production v46 patch 2's build-drift logging. A field engineer diagnosing whether a run is about to replace a newer registered WinRE with an older WIM reads these three values before running production. If the registered version is newer than the build of the WIM the harness sees at the reagentc location, that is a signal — but not necessarily a fault — and the harness reports the values without flagging.

The block does not produce a PASS/FAIL/SKIP record and does not appear in the summary.

#### VMD hardware presence (v18; extended v28)

The VMD section runs the same `Get-PnpDevice` query that production uses, with the same fail-closed semantics. As of v28 the section is preceded by a storage-controller enumeration block that closes the diagnostic gap the ASUS incident exposed: the machine had a controller (`PCI\VEN_8086&DEV_7D0B`) that the manifest did not recognize as VMD, the VMD detector reported "0 of 3 patterns matched", and nothing in the previous output showed the operator which IDs to compare against.

**Storage-controller enumeration (v28).** The block runs first. It reports one of three outcomes:

- **Enumeration failed (NULL).** Prints `Storage controllers  INDETERMINATE (PnP enumeration failed)` in yellow, with a note that production v49 would similarly refuse to certify the candidate if its own enumeration also failed.
- **Enumeration succeeded, zero devices.** Prints `Storage controllers  none present (SCSIAdapter class)` in gray.
- **Enumeration succeeded, one or more devices.** Prints the device count, then one sub-block per device: the friendly name (Cyan), the InstanceId (DarkGray), and each ID in the union of `HardwareID`, `CompatibleID`, and the InstanceId prefix up to the last backslash (Gray).

Software and virtual controllers (`InstanceId` starting with `{GUID}\` or `SWD\`) are skipped, mirroring production v49's software-device filter.

**Manifest VMD patterns.** Immediately after the controller enumeration, the block prints the manifest's `requiredDevices` patterns, one per line, under a `Manifest VMD patterns  N pattern(s)` header. This is the operator's side-by-side view: the machine's controller IDs above, the manifest's expected IDs below.

**Match verdict.** Then the VMD presence verdict:

- **Manifest has no `requiredDevices` patterns.** The section prints `(manifest has no requiredDevices patterns - VMD not applicable)`. This is informational.
- **Enumeration succeeded.** The section prints the matching device count and a `VMD hardware present  True/False` line, colour-coded.
- **Enumeration failed (indeterminate).** The section prints `VMD presence  INDETERMINATE` with the enumeration error message, and a note that production would defer rather than assume absence. Colour-coded yellow.

**Storage driver advisory.** If the manifest detects no VMD hardware but the PC has storage controllers, compare their IDs with the manifest. The diagnostic cannot determine whether the eventual image contains the right drivers. Repair checks the candidate before deployment. Even a matching INF cannot prove that the disk will be visible in recovery.

The `INDETERMINATE` outcome is v18; the storage-controller enumeration, the manifest-pattern display, and the ASUS-shape advisory are v28.

#### Windows Setup state (v13)

Check Windows Setup's `ImageState`. If a value is present and differs from `IMAGE_STATE_COMPLETE`, the diagnostic warns that setup is incomplete. Finish setup before starting Repair.

### Option S — State file parity check

Option S reads the live manifest, checks the OEM package and Intel VMD hardware, and compares the expected deployment identifier (`DesiredStateId` or DSI) with `C:\Recovery\OEM\winre_state.json`. It does not change that file. Keep `WinRE.ps1` beside the test script so it can read the production version.

**PASS means the check ran successfully.** You can get a PASS with a mismatch or a missing state file. Read the verdict and detail before drawing conclusions.

- **DSI MATCH** means the stored ID agrees with current inputs. Repair separately checks the active image, layout, registration, BitLocker and any pending work.
- **DSI MISMATCH** means the stored ID differs. Changes to hardware, Windows, the production script version, the manifest, OEM pack, CPU or VMD hardware can cause this. Repair reassesses the image and layout. Preservation or deferral may apply.
- **INDETERMINATE** means the VMD query did not complete. Investigate device enumeration and repeat the check.

An unavailable production version or indeterminate VMD query produces a SKIP. Missing state alone normally means Repair must assess the machine afresh. A manifest fetch failure or unreadable JSON can produce a FAIL.

Other useful fields include `PendingReboot`, `RepairAttempts`, `EnableFailureAttempts`, the deployed image's servicing metadata (`DeployedWinREMetadata`) and the local hardware and OS identifier (`LocalInputsId`). Compare them with [state and idempotency](state-and-idempotency.md). Option S needs a live manifest and cannot exercise offline fallback.

### Options 2 through 9 and A/B

Options **2** and **3** fetch the manifest and OEM maps. **4** and **5** download and extract a Windows 10 or 11 base image and check its build. **6–9** test driver packages. These options can use considerable bandwidth and scratch space.

**A** runs download tests relevant to this machine. **B** tries both Windows versions and multiple vendors, prompting for the Lenovo machine type. Neither shortcut includes **1** or **S**. Choose them separately if needed.

## The parser self-test

The v40 diagnostic has 23 checks, numbered 1–22 plus 2b. The console uses `[OK]`, `[FAIL]` and `[SKIP]`. The results summary calls a successful check `PASS`. Checks 18–20 inspect executable syntax in the adjacent production script. Check 21 looks for specific text, and check 22 runs an independent arithmetic example.

| # | Check | What it verifies | Since |
|---|---|---|---|
| 1 | reagentc status regex | `(Enabled\|Disabled)` matches at least one line of `reagentc /info` output. | v1 |
| 2 | reagentc location parser | The labelled native WinRE location passes the shared strict parser, including drive-letter, GLOBALROOT and volume-GUID forms. A missing or invalid reported location while Enabled fails. An absent location while Disabled skips. | v1 (updated v40) |
| 2b | reagentc version regex | The version line matches the expected English format. A missing match fails when Enabled and skips otherwise. | v22 |
| 3 | manage-bde protection regex | `Protection On` or `Protection Off` appears. | v1 |
| 4 | manage-bde conversion status regex | A `Conversion Status:` value matches, **or** the string `could not be opened by BitLocker` appears. | v1 |
| 5 | Get-BitLockerVolume shape | `ProtectionStatus` and `VolumeStatus` are non-null. SKIP if not elevated. | v1 |
| 6 | OS resolution | `Get-OSPartition` and `Get-OSDisk` both resolve. | v1 |
| 7 | Get-Partition shape | A sample partition exposes `DiskNumber`, `PartitionNumber`, `Size`, `GptType`, `MbrType`, `IsBoot`, `IsSystem`, `IsActive`. | v1 |
| 8 | WinRE location resolution | The reagentc location resolves to a partition. SKIP if location is empty. | v1 |
| 9 | Get-RecoveryPartitions | At least one recovery partition is detected. If none are detected, the check skips. | v1 |
| 10 | Get-PartitionSupportedSize | Returns `SizeMin` and `SizeMax`. SKIP if no OS partition. | v1 |
| 11 | DISM cmdlets | `Mount-WindowsImage`, `Dismount-WindowsImage`, `Get-WindowsImage`, `Add-WindowsDriver`, `Get-WindowsDriver`, `Remove-WindowsDriver` are all present. | v18 (extended v25) |
| 12 | Get-Disk shape | `Number`, `FriendlyName`, `PartitionStyle`, `Size`, `BootFromDisk`, `IsSystem`, `IsBoot`, `BusType` are present. | v18 (extended v25) |
| 13 | Get-Volume shape | `DriveLetter`, `FileSystemLabel`, `FileSystem`, `Size`, `SizeRemaining`, `DriveType`, `HealthStatus`, `UniqueId` are present. SKIP if no lettered volume to sample. | v18 |
| 14 | CPU generation parser | Fourteen regression cases: 11th/12th/13th Gen, Core, Core Ultra, and negative cases for AMD/Celeron/Pentium/Xeon/Atom return the expected values. | v18 |
| 15 | DesiredStateId | 64-hex, deterministic across repeat calls, VMD-sensitive, ScriptVersion-sensitive. | v18 |
| 16 | Compare-WimServicingMetadata | Eight regression cases covering the DISM servicing-metadata comparison rules. | v25 |
| 17 | Get-StorageControllerDevices shape | Handles the enumeration's three outcomes: a NULL return (indeterminate PnP enumeration) records FAIL, an empty array records SKIP, and a populated array is verified to have objects each carrying `FriendlyName`, `InstanceId`, and `Ids`. | v28 |
| 18 | Native-boot virtual disk guard | Checks a single unfiltered `Get-Disk` call with `-ErrorAction Stop`, the other-disk filter, and a catch that sets `IsNativeBootVirtual` to true and returns the result. | v33 (updated v40) |
| 19 | Storage controller enumeration | Checks the executable `return ,$result` and the two filters that skip software devices. | v33 (updated v40) |
| 20 | Virtual machine detection | Checks the ten signatures and matching loop, combined manufacturer/model string, protected CIM query, and null returns on query failure or missing metadata. | v36 (updated v40) |
| 21 | Partition planning source | Looks for the two expected Int64 shrink and extend comparisons and rejects the two known unsafe `[Math]::Max(0, ...)` expressions. | v39 |
| 22 | Int64 arithmetic | Tests both safe calculations with 3,000,000,000 bytes. Confirms the old form throws with both positive and negative out-of-range deltas. This check runs without `WinRE.ps1`. | v39 (updated v40) |

### What a FAIL means

Read the failed check's detail and the corresponding raw output. Missing privileges, unavailable Windows components, translated command output or mismatched script versions can all cause a FAIL. Resolve the cause before deploying. A source check alone cannot tell you whether this PC can boot into recovery.

The most likely FAILs and their implications:

- **Check 2b (reagentc version).** No version matched while WinRE was Enabled. Check the raw output and its language. The version label may be absent or translated.
- **Check 3 or 4 (manage-bde regex).** Inspect the raw output for C: and verify permissions and language. A failed C: query does not establish the encryption status of a separate recovery partition. Repair checks the target independently and can stop if it cannot confirm decryption.
- **Check 7 (Get-Partition).** Confirm the Storage module is available and the command returns the expected properties.
- **Check 10 (Get-PartitionSupportedSize).** Safe shrink capability could not be established. Investigate the machine-specific failure. A preflight refusal preserves the previous route; OS-fallback is considered only after actual dedicated creation failure and its separate verification gates, not promised after every failed shrink.
- **Check 11 (DISM cmdlets).** A required cmdlet is unavailable. Confirm the Windows DISM module is present and working before attempting to service an image.
- **Checks 12–13 (Get-Disk and Get-Volume).** Inspect the reported error or missing properties before relying on disk or volume classification.
- **Check 14 (CPU generation parser).** A fixed example returned the wrong generation. Check the failing input against the parser. This test does not classify every possible CPU string.
- **Check 15 (DesiredStateId).** A sample ID failed a format, repeatability or sensitivity check. Compare the harness and production implementations before rollout.
- **Check 17 (storage controllers).** Inspect `Get-PnpDevice -Class 'SCSIAdapter' -PresentOnly` for enumeration errors or unexpected results. A genuine empty list is a SKIP.
- **Checks 18–20 (production source).** Verify both scripts came from the same release. Inspect the reported command, filter or failure branch against the table above. A deliberate code restructure may require updating the corresponding test.
- **Check 21 (partition planning source).** Inspect the shrink and extend calculations. The older form overflowed on a roughly 4.9 GB difference on a Surface Pro 3. A source change, including formatting, can break the text match. Verify the arithmetic before deployment.
- **Check 22 (Int64 arithmetic).** Check the PowerShell version and the failing expression. This test runs copies of the calculations in the harness. It does not execute production's partition planner.

### What a SKIP means

A SKIP means the check could not run in the current context. The reasons:

- **Not elevated.** `Get-BitLockerVolume` requires elevation on some machines. The check SKIPs rather than FAILing.
- **The state it inspects is absent.** WinRE location is empty, no OS partition, no lettered volume to sample, or similar. The check has nothing to inspect.
- **Zero devices present (Check 17).** The `Get-StorageControllerDevices` enumeration returns an empty array on some VMs (no SCSIAdapter-class devices). A zero-device result is legitimate; the check SKIPs rather than FAILing. The distinction matters: NULL means the enumeration failed (indeterminate), and an empty array means the enumeration succeeded but found nothing (legitimate). The check verifies both cases.
- **A precondition was not met.** Check 2b skips when no version matches and status is not Enabled. Option S skips on an unavailable production version or indeterminate VMD query. Outside the parser checks, `Test-VmdDrivers` can skip when Intel CPU generation is unknown.
- **Production's source is not adjacent (checks 18, 19, 20, and 21).** All four source-level mirror-binding assertions SKIP when `WinRE.ps1` is not beside `Test-WinRE.ps1`. The SKIP is the correct outcome — the assertion cannot run without the source — and it does not indicate a defect. Place `WinRE.ps1` beside `Test-WinRE.ps1` and re-run to exercise them. Check 22 is behavioral and does not read the source; it does not SKIP on this precondition.

A SKIP leaves the corresponding question open. If it matters to your decision, address the missing prerequisite and repeat the diagnostic.

## Result states

Every test records a result via `Record`:

```powershell
Record -Test "<name>" -Ok $true   -Detail "<description>"                        # PASS
Record -Test "<name>" -Ok $false  -Detail "<description>"                        # FAIL
Record -Test "<name>" -Ok $false  -State "SKIP" -Detail "<reason>"               # SKIP
```

The legacy `-Ok` boolean is still supported: when `-State` is not supplied, the state is derived from `-Ok`. When `-State` is supplied it is authoritative, and `OK` is `$true` only for PASS.

`Show-Summary` prints each result, then the totals. The per-result state tags are colour-coded: green for `[PASS]`, red for `[FAIL]`, dark gray for `[SKIP]`. The totals on the last line are colour-coded: the pass count green when non-zero, the fail count red when non-zero else green, the skip count yellow when non-zero else dark gray.

```
Passed 8, failed 1, skipped 1 (of 10)
```

The BitLocker, target-partition, `ImageState`, Build numbers, storage-controller, and Option S outputs are informational — Option S records a result for the parity check itself but its intermediate verdict output is a separate thing. The BitLocker, target-partition, Build numbers, storage-controller, and `ImageState` blocks do not produce PASS/FAIL/SKIP records and do not appear in `Show-Summary`.

## Non-interactive mode

```powershell
.\scripts\Test-WinRE.ps1 -NonInteractive
```

Runs `Show-SystemDiagnostic`, then `Invoke-AllRelevant`, prints the summary, exits (v38). Before v38, NonInteractive ran only `Invoke-AllRelevant`.

`-NonInteractive` runs the full System Diagnostic (Option 1), including the parser self-test, mirror-binding assertions (checks 18–20), the Int64 source-pattern check (21) and behavioral regression (22), and then the download and extraction tests. It does not run the State file parity check (Option S). So the BitLocker warnings, the target-partition state block, the `ImageState` check, the Build numbers block, the storage-controller block, the sweep-suppression preview, and the parser self-test are printed; the DSI comparison is not. If you need the DSI comparison, run the harness interactively and choose Option S.

The harness exits 1 when any check records FAIL. Otherwise it exits 0, even with SKIPs. Check the summary for coverage. The [repository workflow](#run-the-isolated-tests) uses the separate isolated suites.

## What the harness does not test

The harness is deliberately narrow. It does not and cannot test:

- **Partition creation, deletion, or resize.** No destructive operations.
- **BitLocker preparation or decryption.** No state changes. The BitLocker sections of the diagnostic query `Get-BitLockerVolume` and `manage-bde -status` directly and do not call into production's `Set-RecoveryPartitionReadyForWinRE` or `Test-VolumeEncrypted`.
- **`reagentc /setreimage` or `reagentc /enable`.** No WinRE registration changes.
- **The program lock.** A concurrent Repair can change state during the diagnostic. Run them separately. Concurrent harness runs sharing the same `%TEMP%` also share a run log, even if you choose different test directories.
- **Offline fallback.** Checks that fetch a live manifest cannot establish how Repair would handle an unavailable manifest.
- **State file, checkpoint file, or deferral-marker writes.** Those files are production-only artifacts. Option S reads the state file but does not modify it.
- **The full-update pipeline.** The harness exercises the download and extraction steps in isolation, not the pipeline.
- **The v45 shrink-first pipeline.** The plan, the pre-shrink, the extension path, and the whole-layout assertion are all production-only code paths. See the "v45 destructive-path regression" section below for how they are tested.
- **The v49 pre-deployment gates.** The source-ownership classification, the never-downgrade storage-driver check, the pre-deployment storage-applicability gate, and the native-boot VHDX fail-closed gate are all production-only. The harness surfaces the *inputs* those gates read — the storage controllers (v28), the source-WIM ownership class is not currently surfaced — but does not exercise the gates themselves. See the "v49 destructive-path coverage" section below.
- **Recovery partition cleanup.** The non-OS preview can show which partitions the sweep might skip, preserve or delete. It does not modify them.
- **Task and staging security.** The diagnostic does not register tasks, inspect the backup catalogue or exercise the deployment journal and resume mechanism. See [the security policy](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/SECURITY.md) for trust checks.

The [validation record](#v50-patch-5-validation) distinguishes the paths covered by isolated tests, physical machines and the disposable VM. Some combinations still require native tests.

## Differences from production

The harness mirrors selected production helpers for downloads, extraction and CPU detection. See the `.DESCRIPTION` block in `Test-WinRE.ps1` for the list.

- **VMD packages.** Option 9 checks eligible downloads for the OS and CPU even if the machine has no matching VMD device. Option S and Repair also consider hardware presence.
- **Hardware profile.** The harness reads extra CIM data for display. Option S uses the production input format to compare the deployment ID.
- **Downloads.** The harness uses real network requests and extraction tools. Both scripts specify a 15-second request timeout. Total elapsed time can exceed that interval when testing multiple requests or retries.
- **VMD detection.** A PnP query error leaves VMD presence indeterminate. Check the device inventory before retrying.
- **Location.** The harness can identify a type-coded recovery partition on the OS disk. A Recovery label alone does not qualify a partition for reuse.
- **BitLocker.** The diagnostic displays observations from `Get-BitLockerVolume` and `manage-bde -status`. Repair separately checks OS-fallback eligibility and may prepare a dedicated recovery target. See [recovery partition policy](recovery-partition.md).
- **Image builds.** Option 1 displays the registered Windows RE version and the builds of the active and backup images when available. These readings do not contribute to the deployment ID.
- **Servicing metadata.** Option S displays the saved metadata used to detect image changes. Its DSI verdict does not check the image bytes.
- **Deployment identity.** Option S reads the production version from the adjacent script. Check 15 uses sample versions 44 and 43 to test sensitivity.
- **Layout preview.** Option 1 checks selected partition identities and positions, including an intervening partition. The preview does not prove that Windows will accept a resize.
- **Architecture and local inputs.** Option 1 flags unsupported architectures. Option S compares the local hardware and OS identifier that Repair uses for offline checks.
- **Storage visibility.** Option 1 shows controller IDs and manifest VMD patterns. It cannot tell whether a particular recovery image contains suitable drivers or whether those drivers load at boot.
- **Logs.** The harness replaces `%TEMP%\WinRE-TestHarness.log` on each run. Repair writes separately to `C:\ProgramData\OEM\Logs\WinRE-Manager.log`.

## v50 patch 5 validation

**v50 patch 5 is a stable release.** The physical field records span three production snapshots. Check the dates and hashes below when comparing results.

| Evidence | What it shows |
|---|---|
| [Isolated regressions](#recorded-isolated-results) | 514 distinct checks in 11 suites passed on each of Windows PowerShell 5.1 and PowerShell 7. Eight separate summary-rendering checks passed on each runtime. |
| [Physical PCs](#field-results-after-release) | Ten machines across the [23 October](#recorded-prerelease-field-results--2026-10-23), [24 October](#recorded-prerelease-field-results--2026-10-24) and later field records. Seven recovery partitions were replaced. Two other machines retained their existing images with warnings. The ASUS checks included Backup and a matching-image Restore that needed no replacement. |
| [Hyper-V](#recorded-hyper-v-validation) | A real recovery boot, creation and formatting failures after deletion, exact-image retries, automatic SYSTEM recovery after forced termination, preserved-image relocation and a fresh maintenance install using the installer core. |

Only the Hyper-V control image was booted into recovery during these tests. A successful registration or a passing automated test cannot establish bootability on your PC.

### Run the isolated tests

[GitHub Actions](https://github.com/ArthurJDurand/WinRE-Manager/actions/workflows/validate.yml) parses the PowerShell files and runs each isolated suite in a fresh process on Windows PowerShell 5.1 and PowerShell 7. Open a run for the commit you want to check. The workflow checks the per-suite totals and exit codes. A separate synthetic disk test checks a 4 GiB partition delta. CI also checks UTF-8, common encoding damage and SVG syntax. It does not launch Repair, the live diagnostic harness or a recovery boot.

To repeat the suites on Windows, open PowerShell in the repository root with both runtimes installed. Use a trusted checkout. These tests run local code and create temporary fixtures.

```powershell
$suites = @(Get-ChildItem -LiteralPath .\tests -File -Filter 'Test-*.ps1' | Sort-Object Name)
if (!$suites.Count) { throw 'No test suites found' }
foreach ($engine in 'powershell.exe', 'pwsh.exe') {
    $exe = (Get-Command $engine -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    foreach ($suite in $suites) {
        & $exe -NoProfile -NonInteractive -File $suite.FullName
        if ($LASTEXITCODE -ne 0) { throw "$($suite.Name) failed on $engine" }
    }
}
```

### Isolated regressions

- **RestoreWork and backup cleanup:** refuse directory and child reparse points, unexpected files and subdirectories before deleting expected content. Cover the initial RestoreWork cleanup as well as all later exits. Test WIM-only backups, optional malformed metadata, arbitrary valid selected-directory names, read-only expected files, and a NonInteractive listing that makes no filesystem changes.
- **Harness source bindings:** production readers with an empty `$PSScriptRoot` return unavailable and the dependent diagnostic reports SKIP. Mutating a required command argument or fail-closed catch must fail its binding assertion; adding the old text in a comment must not make it pass.
- **Layout assessment:** an enabled dedicated partition must meet the existing reuse rule and be confirmed unencrypted; an accepted foreign hash does not bypass either check. The HP 14s fixture fails on measured free space, independently of the new-partition creation bucket. A suitable dedicated layout avoids partition work. Encryption alone must not force repartitioning when an adequate partition can be reused and prepared.
- **Registered locations:** exercise the real parser and resolver for drive-letter, GLOBALROOT and volume-GUID paths, including custom folders. Preserve the full folder when locating the WIM and comparing routes. Two folders on one partition must compare differently. An unresolved enabled route must refuse target preparation/copying rather than being treated as an independent target. An empty or absent native location with Enabled status cannot use a stale registry value; Disabled-state fallback remains supported.
- **Ownership and byte preservation:** a foreign accepted hash never becomes `CurrentImageHash`. Copy-only relocation retains the expected SHA256, skips servicing/export, and preserves any legitimate prior manager ownership separately.
- **Deferral reassessment:** freeing enough space within the same formerly proposed 500 MiB bucket permits reassessment. Geometry or target-identity changes invalidate a stale capacity refusal. Execution and verification failures have bounded retries; they do not become indefinite capacity refusals.
- **Pending-operation recovery:** unavailable or untrusted records, missing or changed source bytes, state-write failure, DSI change, stale partition numbers, and interruption during each persisted phase must retain the protected source or refuse mutation. Ordinary workspace/checkpoint cleanup must not delete an unresolved relocation source. Last-resort fallback independently refuses an enabled route that is unresolvable when that helper observes it, including a route lost after the earlier orchestration check.

An isolated test result applies to the exercised fixture and extracted functions. It does not establish that Windows will accept a particular resize or that the resulting WinRE will boot.

### Recorded isolated results

The following suites passed under Windows PowerShell 5.1 and PowerShell 7 during local patch 5 implementation on 2026-10-23–24. They extract the relevant functions/AST and use isolated fixtures; they do not execute a live Repair deployment, the full hardware/network harness or recovery boot.

| Suite | Result | Scope |
|---|---|---|
| [`Test-BackupCleanup.ps1`](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/tests/Test-BackupCleanup.ps1) | 29 PASS | Backup allowlist, ancestry/child junctions, read-only files, relative paths, no-mutation listing and nonrecursive empty-directory removal. |
| [`Test-RestoreCleanup.ps1`](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/tests/Test-RestoreCleanup.ps1) | 29 PASS | All seven production call sites and preparation abort; rollback allowlist, actual junctions, read-only files and replacement/new-child race fixtures. |
| [`Test-HarnessBindings.ps1`](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/tests/Test-HarnessBindings.ps1) | 60 PASS | Production contracts, mutation fixtures, scriptless readers, exact location-helper mirrors, full-directory state extraction and actual diagnostic Check 2 execution; Enabled blank/absent location refusal in both readers. |
| [`Test-DeploymentSafety.ps1`](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/tests/Test-DeploymentSafety.ps1) | 131 PASS | Actual main predicates and extracted layout/journal/deployment contracts with mocked storage, DISM, registration, lock and state providers; ownership, interruption, backoff and failure fixtures, including route loss before last-resort fallback and actual target-selector enumeration failures that must not enter replacement. |
| [`Test-DeploymentProviders.ps1`](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/tests/Test-DeploymentProviders.ps1) | 25 PASS | Exact UTC timestamp parsing, BitLocker-provider fallback, deployment ACL construction and ownership-scoped mount/workspace cleanup; native tools and ACL writes mocked. |
| [`Test-PartitionPreparation.ps1`](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/tests/Test-PartitionPreparation.ps1) | 15 PASS | Actual preparation helper with mocked storage: journal-before-shrink, prepare-before-disable, source drift, reserve checks, geometry restoration and post-deletion failure reporting. |
| [`Test-WinRELocations.ps1`](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/tests/Test-WinRELocations.ps1) | 51 PASS | Real parser, resolver, state reader, matcher, fingerprint and deployment flow; directory aliases, nested decoy WIMs, stale registry masking (including Enabled blank/absent native locations), copy-after-disable, custom-folder Restore/rollback and native path quoting. All providers mocked; proven missing folders remain repairable and missing volume roots refuse. |
| [`Test-OemPackHashes.ps1`](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/tests/Test-OemPackHashes.ps1) | 72 PASS | Actual production/harness downloaders and Lenovo/Dell builder checksum publication; surrounding whitespace, malformed/blank supplied digests, mismatches, dual hashes, failed requests and empty downloads; selected Dell packs, supplied XML whitespace and single-pack Current alias on both runtimes. All network/filesystem providers mocked. |
| [`Test-MaintenanceInstall.ps1`](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/tests/Test-MaintenanceInstall.ps1) | 65 PASS | Actual wrapper install control flow and shared trust policy; owner/ACE/reparse checks, protected descriptors, creation races, hash/registration failure and retained staging after partial publication. Filesystem/task providers are instrumented or mocked; actual nonprivileged CMD export, launcher JSON and command-length checks run. |
| [`Test-VirtualDiskSafety.ps1`](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/tests/Test-VirtualDiskSafety.ps1) | 23 PASS | Actual source with mocked providers: ordinary guest OS-disk eligibility, non-OS sweep suppression and file-backed/unsupported-bus preservation, plus the unchanged native-boot topology refusal. These fixtures do not validate native boot or real partition operations. |
| [`Test-InfHardwareIds.ps1`](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/tests/Test-InfHardwareIds.ps1) | 14 PASS | Actual INF parser, controller enumerator and applicability chain: the observed Hyper-V VMBUS model line, legacy prefixes, case/duplicate handling and multiple IDs; wrong or missing IDs, comment/unreferenced decoys, unreadable INFs and provider failures remain refused. All PnP/filesystem providers mocked. |

The location suite imports and reruns the deployment-safety fixtures as prerequisites; those 131 checks are counted once in the 514-check total across eleven suites. Separate read-only probes on the workspace volume confirmed actual DOS/volume-GUID directory resolution and metadata access under both runtimes. They did not inspect or modify WinRE and are not recovery-boot evidence.

Follow-up review reproduced two pre-fix behaviors in isolated source-extracted fixtures: last-resort fallback disabled an enabled route that became unresolvable after a creation failure, and diagnostic Check 2 falsely failed a valid drive-letter location. The added tests reject those behaviors while retaining fallback recovery for a known partition with an unreadable WIM. These are mocked-provider results, not reports of the inconsistent native state occurring on Windows hardware.

All 22 suite invocations exited zero on Windows PowerShell 5.1.26100.9711 and PowerShell 7.6.8. This run used production snapshot `9CD1EE4D…` and included the Restore reporting correction. The installer failure cases use simulated providers. A [separate Windows test](#recorded-hyper-v-validation) exercised the actual installation core.

**Evidence storage.** SHA256 verification covered all 448 files in the private archive `v50.5-validation-evidence-2026-10-25.zip`. The paths for 23–24 October refer to archive entries unless otherwise noted. The 514-check results are under `v50.5\Isolated Regression 2026-10-24_112509`. Earlier runs of 477, 500 and 514 checks are separate snapshots and do not add to this total. The public workflow provides repeatable checks without publishing private device logs.

### Recorded prerelease field results — 2026-10-23

The eight logs reviewed on 23 October covered four machines. All recorded manager runs ended in SUCCESS. The numbered folders were later reused, so the table preserves that review. The archive's numbered folders now contain only the 24 October batch. The staged Repair/Restore script SHA256 was `A30A3F8767453AE089FC57DC91E9A1FCEA161CAA8DDB9B4A1D27DF8B437CE1E8`, before the checksum and summary corrections. Harness logs identify v40 without a file hash.

| Folder / machine | Observed production work | Harness evidence |
|---|---|---|
| 1 — ASUS, i5-11400 | Two successful fast paths; successful DryRun; 756.4 MiB WIM backup with hash/sidecar verification; Restore verified that the target already matched and performed no replacement. User-owned OEM-parent warning and USB-disk preservation behaved as documented. | Option S state-file parity: 1 PASS, 0 FAIL, 0 SKIP. |
| 2 — Dell Pro 16 PC16250, Ultra 5 235U | Serviced deployment in 5m41s; C: shrank 101 MiB before disable; recovery replaced from 1000 to 1100 MiB. Dell A10 injection verified 64 new packages and 49/49 package-INF matches. One later fast path succeeded. | System diagnostic: 23 PASS, 0 FAIL, 0 SKIP; recovery free space 272.9 MiB. |
| 3 — HP EliteBook 840 G9, i7-1255U | Serviced deployment in 6m44s; C: shrank 301 MiB before disable; recovery replaced from 1000 to 1300 MiB. SoftPaq exit 1168 produced 195 INFs; injection verified 190 new packages and 153/153 package-INF matches. One later fast path succeeded. | System diagnostic: 23 PASS, 0 FAIL, 0 SKIP; recovery free space 349.2 MiB. |
| 4 — Lenovo 21MW / ThinkBook 16 G7 ARP, Ryzen 7 7735HS | Serviced deployment in 3m00s; C: shrank 101 MiB before disable; recovery replaced from 1000 to 1100 MiB. No OEM-map entry or VMD injection; all three storage controllers matched candidate INFs. Three later fast paths succeeded. | System diagnostic: 23 PASS, 0 FAIL, 0 SKIP; recovery free space 306.1 MiB. |

The three full deployments classified their starting image as `Foreign-No-Drivers`, then serviced it. All three observed C: encryption state True before replacement; the later diagnostics showed EncryptionInProgress with ProtectionStatus Off. Those observations establish successful dedicated replacement despite OS encryption, not encrypted-target reuse. Copy hashes, Enabled registration, saved state, LKG refresh and cleanup were verified in the logs. Checks 18–22 passed on all three diagnostic machines. Dell's first manifest timeout recovered; the HP extractor's nonzero exit was accepted only after usable output was verified. ASUS DryRun reported an unknown source build while retaining the correct metadata/hash and fast-path decision.

These logs exposed an inaccurate empty Work performed summary after real work; the follow-up reporting fix records actual completed copies and verification without inventing servicing on copy-only runs. Generated Dell/HP/Lenovo maps also parsed successfully (6/5/926 entries). One Lenovo 20JV / DS121687 checksum had leading whitespace; the builder and both downloaders now normalize edges and refuse supplied malformed hashes. Those edge cases retain isolated regression coverage. The 24 October field runs below exercise populated deployment summaries and an ordinary hash-verified Lenovo download, not the whitespace case or builder publication.

Those runs do not establish recovery boot, transactional Restore replacement/rollback, preserved-foreign relocation, OS-fallback migration, encrypted dedicated-target reuse, missing-location refusal on hardware, or interrupted/post-deletion failure recovery. The ASUS Restore was a verified no-op. The scope concern about Restore's local workspace was independently disproved using the actual deployment function with mocked providers on both runtimes; it does not require a live different-image Restore merely to settle PowerShell scope semantics.

### Recorded prerelease field results — 2026-10-24

Six logs under `v50.5\Prerelease Test Run` contain seven Repair invocations across three machines. Three serviced deployments and four subsequent fast paths all ended in SUCCESS. Every invocation staged production SHA256 `9CD1EE4D247F21546EAFD4BA7304234CD600B2BB21637B4B2C00B3BB3CFC89B6`. The six copies under `v50.5\Field Validation 2026-10-24_152641` have identical hashes and are counted once. Harness logs identify v40 without a source-file hash.

| Folder / machine | Observed production work | Harness evidence |
|---|---|---|
| 1 — HP ProBook 4 G1i 16, Ultra 5 225U | Serviced deployment in 5m44s; C: shrank 301 MiB before disable; recovery replaced from 1000 to 1300 MiB. HP sp173204 produced 195 INFs despite extractor exit 1168; injection verified 190 new packages and 153/153 package-INF matches. One later fast path succeeded. | Diagnostic: 23 PASS, 0 FAIL, 0 SKIP; recovery free space 349.8 MiB. |
| 2 — Lenovo ThinkPad L15 Gen 4, MT 21H4, i7-1355U | Serviced deployment in 2m56s; C: shrank 101 MiB before disable; recovery replaced from 1000 to 1100 MiB. No OEM-map entry or VMD injection; all three storage controllers matched candidate INFs. Two later fast paths succeeded. | Diagnostic: 23 PASS, 0 FAIL, 0 SKIP; recovery free space 306.7 MiB. |
| 3 — Lenovo ThinkPad L16 Gen 1, MT 21L3, Ultra 7 155U | Serviced deployment in 3m39s; C: shrank 101 MiB before disable; recovery replaced from 1000 to 1100 MiB. Lenovo package SHA256 verified; injection added 14 packages with 14/14 package-INF matches. One later fast path succeeded. | Diagnostic repeated twice: 46 cumulative PASS, 0 FAIL, 0 SKIP; 23 checks per repetition, recovery free space 303.2 MiB. |

All three starting images were `Foreign-No-Drivers` and were serviced. Each deployment verified candidate storage-ID matches, the new unencrypted recovery partition, copied WIM hashes, Enabled registration, saved state and the LKG copy. Later fast paths accepted matching state and reported no byte drift. C: was reported encrypted before replacement; subsequent diagnostics showed EncryptionInProgress with protection off. The logs establish successful dedicated replacement during OS encryption, not encrypted-target reuse or recovery boot. HP's download had no supplied integrity digest; Lenovo's supplied SHA256 was verified. No secondary disks were present, so these runs do not test the non-OS sweep exclusions.

The deployment Work performed summaries now include completed copies and final verification. The diagnostic wording has since been clarified to include the existing USB/unsupported-bus sweep exclusions, remove stale current-version references and avoid implying that an INF match proves bootability; no partition or driver policy changed. The 60-check harness-binding suite passed again on both PowerShell runtimes after that wording change; those logs are retained with this field record. The recorded 92 diagnostic passes are four repetitions of the 23-check diagnostic across three machines, separate from the 514 isolated checks above. Native manager-process exit codes were not captured independently.

These physical runs did not test image preservation, OS-fallback migration, encrypted recovery partition reuse, Restore replacement or rollback, missing-location refusal, malformed checksums, maintenance installation, interrupted deployment or recovery boot. See the [later field results](#field-results-after-release) and [separate VM results](#recorded-hyper-v-validation).

### Field results after release

Three additional Windows 11 PCs ran Repair. Only entries marked `v50 patch 5` were counted. Both Dell logs also contained runs of older versions.

| Date | PC and Windows build | Result | Recorded work |
|---|---|---|---|
| 2026-10-26 | Lenovo 12CE, build 26200 | SUCCESS · 4m26s | Serviced the image, shrank C: by 101 MiB and replaced the 1000 MiB partition with a 1100 MiB one. Verified the dedicated image and registration. |
| 2026-11-01 | Dell Vostro 16 5630, build 26300 | WARNING · 32m16s | Preserved an existing image with 67 third-party drivers. Registered and final SHA256 matched (`4A8B84B4…`). |
| 2026-11-02 | Dell Vostro 3520, build 26300 | WARNING · 12m17s | Preserved an existing image with 65 third-party drivers. Registered and final SHA256 matched (`FB5D9BD4…`). |

Both Dells had stale state and were already registered on a dedicated partition. Repair classified the images as `Foreign-With-Drivers` and reported `PRESERVED-DEDICATED` on the existing partitions. Neither run demonstrated relocation or a repeat fast path for a previously accepted hash. The observed durations include image checks and do not predict how long Repair will take on another machine.

All three runs reported `DEPLOYMENT VERIFIED`, including the dedicated registration, image hash, servicing space and saved state. All three also warned about the trust of the parent folder `C:\Recovery\OEM` and recorded removal of the temporary resume task and staging directory. Review [staging security](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/SECURITY.md) even after a SUCCESS summary. The logs do not independently capture process exit codes or recovery boot.

Each of the three logs records the same staged script SHA256 `CD36A540055F51A602F06996C4DA38DE9737E573C52FBAC09EC332B392C0AC75`. This matches the original [release source at 02d5beb](https://github.com/ArthurJDurand/WinRE-Manager/blob/02d5beb6f20c6ace7fa347c231ea1e531b145e3e/scripts/WinRE.ps1) encoded as UTF-8 with LF line endings and no byte order mark. The original GitHub ZIP used CRLF and a byte order mark, giving `1995348F…` for the same text.

### Disposable Windows transitions

This table describes the test plan. See [recorded outcomes](#recorded-hyper-v-validation) for the cases actually exercised. Before each destructive test, make sure you can restore the disposable VM from a snapshot or full disk image. Record the original layout, BitLocker conversion and protection state, registered route and WIM SHA256. Retain original logs privately.

| Starting condition or injected failure | Expected evidence |
|---|---|
| Accepted foreign WinRE on decrypted C:; safe dedicated target available | Byte-identical image on an adequately sized dedicated partition; registration checked; foreign ownership remains separate. |
| Accepted foreign WinRE on encrypted C: | Safe dedicated preparation is attempted without decrypting C:; failures before switching retain the old registration and verified source. Do not assume the old OS-fallback route is bootable. |
| Current manager-owned image; layout alone is inadequate | Copy-only transition; no strip, injection, ResetBase, provenance write or export. |
| Adequate dedicated foreign image | No unnecessary partition work; observed status and preservation are reported separately. |
| Adequately sized encrypted dedicated target | Healthy-layout exit refused; reuse and in-place preparation attempted where safe, without requiring repartitioning solely because of encryption. Unknown state does not prove eligibility. |
| Active dedicated route expressed by drive letter or alternate volume spelling | Active target identified before any WIM replacement; disable precedes active-target copying, and the exact registered folder is retained. |
| Shrink or pre-delete verification fails | Old route and recoverable image remain; accurate deferral/retry behavior. |
| Active recovery partition is deleted, then creation, format, attributes or drive-letter assignment fails | Retained independent source and durable operation record; no false rollback or healthy-route claim; fatal failure when no acceptable route can be verified. |
| Deployment, `/setreimage` or `/enable` fails | Verify the actual post-failure destination/registration, retain recovery material and task where unresolved, and report the correct code. |
| Dedicated creation actually fails; C: fully decrypted, geometry verified, no acceptable existing route | A last-resort OS route is accepted only after location/hash/enable/state checks; warning 2, retained Registered journal/candidate/task and one-hour retry delay. Preflight deferral and encrypted C: do not authorize it. |
| State persistence fails after a valid dedicated route is established | Keep the valid route; retain the source and operation record; report the persistence failure. |
| Process kill or reboot between persisted phases | Next Repair run inspects current layout and expected bytes before acting; no blind replay of old partition numbers. |
| Recovery boot after successful registration | Actually enter WinRE and verify that the OS disk and expected inputs are usable. `Enabled` and matching SHA256 alone do not establish this. |

The disposable Windows 11 Pro guest ran build 26300 on one GPT virtual disk. C: was fully encrypted with protection off. WinRE was Enabled on a 917 MiB recovery partition. The 24 October baseline and initial tests are archived under `v50.5\Hyper-V Baseline 2026-10-24_012341` and `v50.5\VM Validation 2026-10-24`. The test checkpoints were retired after validation.

The first Repair (`E905E53D0C1749559E80A77DFD3252F638B3960368425C66D82AAEF3CCEE84CC`) exited 2 before partition work. The applicability check falsely rejected the Hyper-V SCSI controller. Registration, geometry and the registered WIM hash remained unchanged. A read-only probe found its VMBUS ID in `wstorvsc.inf` line 35. The parser fix has 14 isolated cases. The next attempt (`A3E758…`, `ControlFixed`) failed to load the external runner's `Storage` module before production ran. The completed tests below used a later snapshot.

### Recorded Hyper-V validation

Recorded on 2026-10-24. Evidence: `v50.5\VM Validation 2026-10-24_155531`, including `verified-VM-results.md`, per-case logs, runner/post-state records and boot screenshots. Production remained SHA256 `9CD1EE4D247F21546EAFD4BA7304234CD600B2BB21637B4B2C00B3BB3CFC89B6` throughout these cases.

| Case | Recorded outcome |
|---|---|
| `ControlCurrent` | Production/runner 0; real 917→1100 MiB recovery replacement, Enabled registration and saved state. Original outer exit field is null, not independently measured 0. |
| Control recovery boot | The corrected applicability check matched the Microsoft Hyper-V SCSI controller. WinRE menus and an `X:\Windows` command prompt were captured. DiskPart showed the OS disk online via VMBUS and SAS. The guest's SYSTEM hive was readable. Returning to Windows retained Enabled registration and the exact AC5E080A… WIM hash. |
| `NewPartitionCurrent` → `NewPartitionRetry` | Three injected creation failures after actual old-recovery deletion: fatal 3, C: size restored, WinRE Disabled; candidate/journal/task retained. Normal retry exited 0 and deployed that exact FECAA125… candidate. |
| `FormatVolumeCurrent` → `FormatVolumeRetry` | One injected format failure after real partition creation: orphan removed, C: size restored, fatal 3 with recovery material retained. Normal retry exited 0 with the exact 06871360… candidate. |
| `InterruptedCurrent` | PID 4904 forcibly killed during a 30-second test-provider hold after deletion; exit -1, no runner-finally result. Journal/candidate/task survived, C: remained shrunk. After reboot, the actual task ran as SYSTEM, 16:43:08–16:45:50, with Scheduler event 201 result 0 and event 102 completion. No manual Repair launch; no additional shrink. Registered/saved hash matched retained 0DE3F537…; pending material/task removed. |
| `ForeignPreserveCurrent` | Fourteen actual non-inbox drivers classified `Foreign-With-Drivers`; unchanged 817429179-byte WIM relocated 917→1100 MiB. Production/runner/outer exit 2, `PRESERVED-DEDICATED`, Enabled; deployed/accepted hash 4AE2BD8F…, `CurrentImageHash` empty. Pending material/task/staging removed. |
| `MaintenanceNativeCurrent` | Actual install core/native providers exited 0. Trusted installed 9CD1… copy, SYSTEM principal and boot+5m / every-30-days-at-03:00 triggers verified. The exact newly registered task was then removed; installed file retained. Full menu/UAC and scheduled task execution were not tested. |

Between this VM snapshot and the original release, only `Write-RunSummary` changed executable code. On unresolved outcomes, empty lists now say `(none recorded; see detailed log)`. The original ZIP's `WinRE.ps1` SHA256 was `1995348FF178BF0F1FD3B48740519475D4C66511FAFCC56FB2FB8CBB22FF48E9`. Eight separate renderer checks passed under each PowerShell runtime. The other 124 function bodies and the code outside the renderer had identical executable tokens. The native VM results remain bound to `9CD1EE4D…`.

The December documentation refresh changed only comments in both PowerShell entry points. The refreshed ZIP’s `WinRE.ps1` SHA256 is `4F4C8897CBF5670313BCC216807E52436E82A9A2483D5184E6E70037B1F2E594`. The Windows tests run on the refreshed source. Earlier machine tests keep their original hashes.

The foreign fixture was prepared separately from a verified baseline WIM and an official Lenovo 14-driver WinPE pack. Production then preserved those completed fixture bytes; this was not a captured vendor field image.

The guest used GPT with Recovery immediately after C:. The OS volume was encrypted and unlocked with protection Off. Fault overrides applied only to the test process. For the two immediate manual retries, the tester archived and removed the execution-deferral marker while retaining the journal and candidate. Those retries did not test natural cooldown expiry. Restoring C: size did not restore deleted recovery content.

The control boot demonstrated access to the OS disk. It did not test every recovery tool or physical driver. The forced failure tests demonstrate resumable recovery. Partition replacement is **not atomic** and WinRE can be unavailable between failure and retry.

Unverified cases include the four [historical failure branches](#v46-patch-2-hardenings-inside-the-post-deletion-gate), intervening-anchor or MBR failures, fully decrypted OS-fallback, protection On or locked BitLocker, native-boot VHDX, encrypted-target reuse, previously accepted foreign-image repeats and booting the preserved image. Keep the [post-deletion procedure](#the-post-deletion-failure-test-gating) for changes to those paths.

## v45 destructive-path regression (recommended)

The v45 patch 1 changes to `Ensure-AdequateRecoveryPartition` are the largest rework of the destructive path since v43. The reorder moves the shrink into the reversible window; the geometry model changes from deficit-plus-slack to single-boundary; the plan gains several validity checks; the deletion loop reorders the active partition last; a post-delete extension path with a safe fallback replaces the pre-delete extend; and a whole-layout assertion verifies the created partition's geometry. The happy path through these code paths has been exercised end-to-end on a disposable Hyper-V VM (2026-10-02 08:56).

The v46 patch 1 cycle added three physical-hardware exercises on top of the VM run: two clean-path runs on different vendors, and the plan-rejection exercise on the machine that motivated the fix.

**`Assert-RecoveryPartitionLayout` has been exercised in the passing case.** The Dell Latitude 3540 and the HP EliteBook 6 G1i 16" both took the v46 patch 1 destructive path on 2026-10-02 and both logged `Verified recovery partition layout: disk 0 partition 4, offset O MiB, size S MiB` before reaching `DEDICATED`. Both runs also confirmed the C:-to-recovery gap and the disk-end trailing reserve were within tolerance, which is what the assertion exists to verify. This is the first physical-hardware exercise of the whole-layout assertion on the v45/v46 pipeline.

**The plan-rejection check has been exercised in the rejecting case.** The Lenovo IdeaPad 3 15IAU7 that motivated v46 patch 1 took the v45 patch 1 pipeline on physical hardware and the post-delete geometry check in `Ensure-AdequateRecoveryPartition` (`$plannedEnd -gt ($diskSizeNow - 1MB)`) correctly rejected the plan: `Get-PartitionPlan` had computed `tailEnd` from a factory-provided partition ending exactly 1 MiB past the disk-end reserve, `AlignedManagedExtentEnd` landed 1 MiB past the reserve, and the post-delete check refused to proceed. The machine fell into OS-fallback with a state file that matched the failing `DesiredStateId`, so subsequent scheduled runs accepted the state and did not retry — the machine stayed in OS-fallback until an operator manually deleted the state file. Under v46 patch 1's clamp the same layout produces a valid plan; the second full-update run (after the state-file reset) reached `DEDICATED`. This is the first physical-hardware failure of the v45 destructive path, and the first time the post-delete check fired outside a test harness.

### v47 patch 1 destructive-path coverage (historical)

This subsection records the position at v47 patch 1. For later coverage see the [patch 5 evidence](#v50-patch-5-validation). The ASUS PRIME H510M-D covered the non-destructive paths at v47 patch 1. The gaps then were as follows.

- **The strip stage with a non-zero third-party driver set.** The ASUS run's strip was a no-op. The loop that removes published OEM#.inf entries one at a time, re-enumerates, and reaches zero was validated by an earlier real-machine F1/F2/F3 experiment, but has not been exercised inside a v47 production run.
- **The strip-failure abort path.** The candidate-rejection path (dismount `-Discard`, checkpoint rollback to Step 2, stale-artifact cleanup) has not run in the field.
- **The source-selection LKG-comparison and GitHub cold-start branches.** The ASUS run took the "registered" branch through its "no hash-validated LKG present" sub-path. The two remaining branches were not reached.
- **The pre-`/disable` race-detector abort path.** No drift occurred, so the abort branch has not fired.
- **The metadata-triggered rebuild branch.** The registered metadata matched the last-deployed on the first fast-path run.
- **The WIM_READY checkpoint save and resume round trip.** The ASUS run completed its deployment in one execution.
- **The destructive partition paths under v47.** Pre-shrink, partition delete, `New-Partition`, the whole-layout assertion, and the post-delete extension fallback were not reached — the existing recovery partition was reusable.

The v45 destructive-path VM test documented below remains the recommended next step before broad rollout under v47. It should be followed by a canary on a machine with an OEM driver pack so the strip-and-reinject loop runs against a non-empty set. These paths are covered by inspection, by the earlier F1/F2/F3 strip experiment, and by the mocked-geometry test plan documented below.

**v48 patch 1 coverage (historical).** The intervening-anchor happy path is field-verified on the AMD Ryzen 7 5825U machine that motivated it (2026-10-06), on the exact `C: | D: | Recovery` layout. The v48-specific code paths that remain unexercised on any storage are: the intervening-anchor post-deletion failure behaviour (the same class of residual documented for the non-intervening path); the v48 multi-intervening rejection and surplus rejection; the transactional WIM replacement's rollback branch (a copy failure mid-replacement); the architecture gate on ARM64 hardware; and, from v48 patch 2, the source-WIM hash cache fix on the enable-only fallthrough path. The remaining v47 gaps also stand: the strip stage against a non-zero third-party driver set, the OEM pack or VMD injection paths, the metadata-triggered rebuild branch, the pre-`/disable` race-detector abort branch, and the WIM_READY checkpoint save/resume round trip. The deliberate post-deletion failure test remains the gate for future changes to the post-deletion segment. See the "v48 patch 1 destructive-path coverage" section below.

### v48 patch 1 destructive-path coverage

The v48 patch 1 release introduces five changes: intervening-partition handling, the architecture gate, `LocalInputsId`, LKG-by-hash at any discovered recovery location, and transactional WIM replacement. The four that are covered below are listed first; the fifth (LKG-by-hash) is a source-selection change and is not covered here. Two additional sub-case gaps of the intervening-partition handling are listed after the four.

- **Architecture gate.** Unexercised on ARM64 hardware. A live run on any non-x64 host should exit `EXIT_WARNING` before any state mutation; a live run on an x64 host should log `Architecture gate passed: x64` and continue unchanged. The gate has no DryRun carve-out: a dry run on a non-x64 host also exits `EXIT_WARNING` unconditionally.
- **`LocalInputsId` offline-drift guard.** Unexercised on the offline path. The test shape: a machine whose stored `LocalInputsId` was written by a prior run, taken offline, and whose hardware or OS build is changed while offline (VM snapshot manipulation or an in-place build change), then run with the manifest unreachable. The run should exit `EXIT_WARNING` with the `Offline fallback: stored LocalInputsId ... does not match` line rather than take the fast path.
- **Transactional WIM replacement rollback.** Unexercised. The rollback branch fires when a copy fails mid-replacement after the previous WIM has been preserved. The test shape: mock `Copy-Item` to fail on the new-WIM copy, confirm the rollback copy is restored and hash-verified, and confirm the log shows `Rollback copy restored to <path>` before the run returns to the enable attempt.
- **Intervening-anchor post-deletion failure.** Unexercised on the intervening path. This is the same class of residual the deliberate post-deletion failure test exercises for the non-intervening path: the anchor is shrunk, the recovery partition is deleted, and a later step (create, format, drive letter, or extension) fails. Follow the setup and recording requirements in "The post-deletion failure test (gating)" above, on an `C: | D: | Recovery` VM.
- **v48 multi-intervening rejection.** Unexercised. A `C: | D: | E: | Recovery` layout rejects with the enriched separation reason. Confirm the plan rejects the layout with the enriched message and the run defers without touching the machine.
- **v48 surplus rejection.** Unexercised. A layout where the recovery partition being reclaimed is larger than the new bucket size rejects with the named surplus reason. Confirm the plan rejects the layout with the named surplus reason and defers without touching the machine.

### v49 destructive-path coverage

v49 introduced pre-deployment checks, a temporary resume task, Backup and Restore. The scenarios below distinguish recorded results from tests that still need Windows fixtures.

- **Source ownership.** Field records include servicing of images classified as `Foreign-No-Drivers` and [preservation](#field-results-after-release) of `Foreign-With-Drivers` on existing dedicated partitions. [Hyper-V](#recorded-hyper-v-validation) also exercised preserved-image relocation. To test all four classes, prepare a separate fixture for each. Confirm the logged ownership decision and whether the run skips stripping, performs servicing or preserves the existing bytes. Include both `Manager-Owned` and `Manager-Lineage` and record the actual layout decision.
- **Never-downgrade storage-driver check.** Unexercised in the field. The check runs during the injection stage. The test shape: a VM whose registered WinRE carries a version N storage driver, and a candidate package that resolves to version N-1 of the same driver. Confirm servicing edits are discarded, the original hash-verified source is preserved, and the log names the driver and both versions. Patch 5 then assesses dedicated layout independently; record relocation/deferral, accepted ownership fields and the actual final exit code. Confirm the reverse (a candidate with a newer version) is injected normally.
- **Storage applicability.** The [Hyper-V test](#recorded-hyper-v-validation) exercised a false refusal and the corrected match. A separate test needs a deliberately missing driver. On a disposable VM, arrange for one present storage controller to have no matching INF in the candidate, including the base image and any OEM or VMD additions. Confirm that Repair refuses the image before partition changes, logs the unmatched controller and exits with a warning.
- **Native-boot VHDX fail-closed gate.** Unexercised on native-boot hardware. The fixture must expose a `File Backed Virtual` OS disk and a separate nonvirtual disk to the running OS; an ordinary Hyper-V VM backed by a host VHDX is not this topology. Invoke the default Repair action and confirm `EXIT_WARNING` with the topology-named refusal before Repair partition or WinRE changes. Earlier logging/staging can occur. This fixture does not establish Backup/Restore coverage because those actions dispatch before the gate.
- **Backup action.** Exercised on the clean path by the wrapper. The failure branches (a source-WIM read error, a destination-write error, a copy hash mismatch, a drive-letter exhaustion) have not been exercised. Test each against a VM: mock the source read to fail, mock the destination write to fail, tamper with the copy to cause a hash mismatch, and exhaust drive letters. Confirm the run exits with a non-zero code, the machine state is unchanged, and the log names the specific failure point.
- **Restore action.** The 23 October ASUS run found an already matching image. On a disposable VM, test a different image and force failures during deployment, `/setreimage` and `/enable`. Record the target hashes before and after each failure, attempted rollback, registration, state, checkpoint, deferral marker and temporary resume task. A copy failure can leave the original bytes intact, allow a verified rollback or leave the target changed or unreadable. Later registration and enable failures can leave the replacement in place. Confirm that a failure to prove the target unchanged invalidates the old state and retains the resume signal. Test re-enable failure separately, even with identical bytes.
- **Temporary resume task.** The [forced termination case](#recorded-hyper-v-validation) exercised real SYSTEM recovery. Test other phases, Ctrl+C, unhandled errors, a reboot mid-run and Restore failures separately. Record whether the task and trusted staged copy remain and what action actually runs after restart. Without a working Ctrl+C probe, Ctrl+C alone cannot retain the task. Other persistence conditions still apply.
- **Stable install location, trust and copy-hash verification.** Earlier wrapper runs exercised the original clean-copy path. Patch 5's native fresh installation is recorded above; updates and real installation-failure paths still require their own Windows VM confirmation. Isolated fixtures must cover untrusted/reparse parents and files, creation races, staging/hash failure and retained previous bytes/task. On the VM, confirm both a fresh install and an update register the verified installed path as SYSTEM; refusal must not repair an untrusted existing ACL automatically. A pre-publication failure must leave an earlier installed copy intact. Record staging and final-file failures separately.

Each of these tests should be recorded with the same data the v45 / v46 tests record: the VM setup, the branch that fired (with the log line), the machine's end state, the exit code, and any divergence from the documented behavior.

### v46 patch 2 hardenings (inside the post-deletion gate)

The v46 patch 2 cycle added four safeguards to `Ensure-AdequateRecoveryPartition`. Each remains within the [post-deletion test requirements](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/CONTRIBUTING.md#the-remaining-gated-scope) for future changes.

- **Pre-deletion resolver guard.** Refuses the destructive sequence when WinRE was `Enabled` and its registered location cannot be resolved to a partition. As of v48 patch 1, fires ahead of the pre-shrink and ahead of `reagentc /disable`, so the machine is left with WinRE still `Enabled` and the old recovery partition intact.
- **Extension-fallback bucket cap.** Caps the extension-failure fallback at the plan's bucket size, not the full remaining extent, preserving the 2 GiB managed-recovery ceiling.
- **Layout-assertion fail-closed branch.** `Assert-RecoveryPartitionLayout` returns `$false` when `Get-OSPartition` returns nothing, rather than skipping the C: adjacency check.
- **Deletion-failure partial-rollback reporting.** The deletion-failure branch captures the `Restore-OSPartitionSize` and `Restore-PreviousWinRERoute` results separately, and reports a distinct reason when the route is restored but C: geometry is not verified.

The 24 October VM tests targeted creation and format failures. They did not deliberately trigger the four failure branches above. For future changes, report which branches a new test actually reaches and list those left untested.

### The post-deletion failure test (gating)

The original v45 failure case remains the motivating test: an active recovery partition is deleted, every subsequent creation or formatting attempt fails, and encrypted C: prevents OS-fallback. Restoring the size of C: cannot recreate the deleted recovery partition. Patch 5 adds an independent protected WIM and pending-operation record, accurate fatal reporting, and a resumable fresh assessment; it does not make partition replacement atomic.

**Before shipping a change to this segment, record a deliberate failure test for the affected path.** The [24 October cases](#recorded-hyper-v-validation) show which failures were tested for v50 patch 5. A passing isolated test cannot replace that native evidence. See the [contribution requirements](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/CONTRIBUTING.md#the-remaining-gated-scope).

**Setup.**

- Use a disposable Windows VM that can be restored from a snapshot or full disk image. Save the original partition layout, registered WinRE location/status, active WIM hash and BitLocker conversion/protection state.
- Start with an active, type-coded dedicated recovery partition that fails the reuse rule and is included in the planner's deletion set. A stale state file alone does not force partition replacement when the existing partition is adequate.
- Encrypt C: and confirm it is not FullyDecrypted. Do not run this exercise on a personal or production machine.
- Inject failure at New-Partition or Format-Volume only after the deletion loop. Ensure all creation retries fail. Keep an uninjected run and snapshot for comparison.

**Procedure and expected evidence.**

1. Run the patch 5 Repair action and retain its complete log and actual process exit code.
2. Before any partition mutation, verify that the protected independent candidate and its journal exist, that the expected SHA256 matches, and that the recorded OS identity matches the VM. Capture the journal again after failure.
3. Verify shrink-before-disable sequencing and actual deletion of the active recovery partition. If failure occurs earlier, the test has not reached the gated case.
4. For creation failure, verify the bounded three attempts. For formatting failure, verify orphan removal. Check whether restoring the resize target to its original size actually succeeds; record partial restoration as such.
5. Verify that encrypted C: prevents fallback and that an unverified or missing recovery route returns **3 (fatal)**. Warning 2 is insufficient for the loss of the active route. The protected WIM, journal and resume task must remain.
6. Reboot with the injection still active. Verify that the pending operation is read before ordinary servicing/network preparation and that current topology is reassessed without replaying stale partition numbers. Record any retry delay.
7. Remove the injection and retry. Verify a single adequate dedicated partition, the registered destination's exact expected hash, Enabled status, ownership fields and durable state read-back. Only then may the journal and candidate be retired.
8. Boot the resulting WinRE and verify storage access. Registration and hash checks alone do not prove recovery boot.

Repeat on a fully decrypted OS volume to exercise the constrained last-resort fallback: actual dedicated creation failure, verified geometry and no acceptable route to retain are required. A verified OS-fallback returns warning 2 and keeps the Registered journal, candidate and task for a later dedicated retry. Capacity/preflight deferral must never trigger fallback.

Also repeat on the supported intervening-anchor layout. Record the anchor's original and final geometry separately from C:. A successful size restore is not proof that a deleted partition or its contents were restored.

Record the Windows build, script version, injection point/method, partition inventories, hashes, native-tool results, persisted phases, exit code, task state, and recovery-boot result. Investigate any divergence before release; update the documentation from observed evidence rather than accepting the expected result as proof.

### Paths that need coverage

- **Pre-shrink failure.** All three shrink attempts fail; the script restores C: to its recorded original size, returns `Deferred` with `RetrySuppressible = $true`, preserves the existing route, and writes the deferral marker.
- **Post-delete extension failure.** The plan calls for extension into the freed space; the extension fails after three tries; the safe fallback places the recovery partition at the current C: end, sets `$Script:nonFatalWarning`, and continues with WinRE deployable. If the fallback size is too small, C: is restored and the function returns `$null`.
- **Whole-layout assertion.** `New-Partition` returns success but the actual geometry does not match the plan (wrong offset, wrong size, overlap, or a trailing extent that exceeds one alignment block); `Assert-RecoveryPartitionLayout` fires, `Remove-OrphanPartition` deletes the newly created partition, and the function returns `$null`.
- **Deletion-failure route restoration.** A deletion fails mid-loop while WinRE is disabled; the script restores C: to its original size, calls `Restore-PreviousWinRERoute`, and either returns `Deferred` (route restored) or `$null` (route not restorable). `Test-WinRELocationMatches` handles the GLOBALROOT-vs-Volume-GUID form difference.
- **Plan validation edge cases.** Each rejected layout (blocking non-recovery partition after C:, non-contiguous recovery partition, recovery-typed partition over 2 GiB, cross-disk inventory, insufficient aligned space) returns `Deferred` without touching WinRE or any partition.
- **Deferral marker lifecycle.** Capacity refusals are reassessed on each attempt. Execution failures use a one-hour retry delay with bounded work per attempt; an expired, legacy or invalid future timestamp cannot suppress work indefinitely. A verified adequate dedicated route can commit before checking the delay. An unresolved journal and candidate survive ordinary marker or DSI changes.
- **MBR support.** The destructive path on an MBR disk uses `-MbrType 0x27` at creation and `set id=27` in `Set-RecoveryPartitionAttributes`. The MBR attribute-application branch was exercised on a Win10 MBR VM (2026-10-02 09:41, reuse path); the MBR destructive path has not been exercised on any storage.

Each of these tests exists to protect a specific invariant from `architecture.md`. The pre-shrink and deletion-failure tests are direct exercises of **Rule 2** — a failing pre-shrink must leave the old recovery route intact, and a failing deletion must attempt to restore it. The whole-layout assertion and the plan-validation edge cases are **Rule 1** tests — the destructive sequence must refuse to proceed on a layout it cannot prove safe. The deferral marker lifecycle is a **Rule 4** test — the marker is the mechanism by which "do no work unless needed" is enforced across a run that has deferred. The MBR test confirms **Rule 1** on a partition style that has not yet seen a field exercise.

### How to run these tests

Each test needs a different starting state. Use a snapshot-restorable VM; the destructive path is only safe in a disposable context.

- **Pre-shrink failure.** Delete the state file to force the full-update path, then force the planned `Resize-Partition` to fail while keeping the geometry plan valid. Mocking `Resize-Partition` is the deterministic option; a storage-level resize failure is the realistic one.
- **Post-delete extension failure.** Requires the plan to call for extension (the surplus case). Mock or force `Invoke-OSPartitionExtend`'s retries to fail and verify both branches: the fallback succeeds when the remaining extent is at least the bucket size, and returns `$null` when it is not.
- **Whole-layout assertion.** Mock `New-Partition` to return a partition at the wrong offset or size, or use a VM whose storage layout causes the resize to land off-boundary.
- **Deletion-failure route restoration.** Mock `Remove-Partition` to fail on a non-active partition while the active partition remains in the deletion list. Verify the active partition was deleted last and that `Restore-PreviousWinRERoute` was attempted.
- **Plan validation edge cases.** Construct each rejected layout on a VM's virtual disk and verify the plan returns `Deferred` with no partition or WinRE change.
- **Deferral marker lifecycle.** Run the pre-shrink failure test, re-run during its execution delay, then re-run after expiry. Separately trigger a capacity refusal and free enough space without changing DSI; the next run must reassess it. Confirm that none of these operations deletes the unresolved journal or candidate.
- **MBR.** Set up an MBR VM with a type-coded recovery partition; run the full-update path and verify the created partition carries MBR type `0x27`.
- **Post-deletion failure.** See "The post-deletion failure test" above — the setup, procedure, expected sequence, end state, and recording requirements are all documented there.
- **v49 pre-deployment gates.** See "v49 destructive-path coverage" above — the setup, expected behavior, and high-signal branches are documented there.

### What to record when a test is run

For each test, record:

- The test name and the path being exercised.
- The machine setup (vendor, model, OS build, disk partition style, C:'s encryption state).
- Whether the intended branch fired (identify the log line).
- The end state: C: size, partition count, WinRE status, registered location.
- The exit code.
- Whether the deferral marker was written, honored, or cleared.
- Whether the resume task is present after the run (v49 tests).
- Any divergence from the expected behavior.

Keep original logs private. When reporting a bug, share the setup and relevant redacted log excerpts. Remove personal identifiers, machine names, sensitive paths, recovery keys and credentials. Follow [the security policy](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/SECURITY.md) for vulnerability reports.

## Adding a test

For an isolated suite under `tests/`, update the expected counts in [the validation workflow](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/.github/workflows/validate.yml). Run it under both PowerShell versions. Keep live Repair and hardware or download checks out of isolated suites.

To extend the live diagnostic harness, edit `Test-WinRE.ps1`.

1. Write a function that follows the existing pattern: log via `Say`, record the result via `Record`.
2. Add a menu entry in `Show-Menu` using the `MenuItem` helper and pick a shortcut-letter colour from the palette already in use.
3. Add a case to the `switch` in the main loop.
4. If the test should run as part of "all relevant for this machine," add it to `Invoke-AllRelevant`.
5. If the test downloads anything, apply `-TimeoutSec $NetworkTimeoutSeconds` to every network call. The harness's `$NetworkTimeoutSeconds` is declared at the top of the file and matches production's value.

For diagnostic output added to Option 1 or its sub-sections, use `Write-Diag` for free-form lines and `Write-KV` for aligned key/value pairs. The caller chooses the colour in both cases; there is no automatic severity mapping. For values inside tables, follow the pattern of the surrounding table and pick a colour from the restricted palette (Gray, DarkGray, Cyan, Green, Yellow, Red, Magenta, White).

When adding a check to the parser self-test, use the pattern of the existing checks: enumerate the object's expected properties, compare against the observed shape, record `PASS` when all are present, `FAIL` when one is missing, and `SKIP` when the state the check inspects is legitimately absent. A check that a machine can be in without fault should SKIP rather than FAIL — for example, the `Get-StorageControllerDevices` shape check (v28) SKIPs on zero devices because a VM with no SCSIAdapter-class devices is a valid configuration.

Do not add tests that modify the machine's state. The harness may manage its own scratch artifacts, but must not modify the live WinRE configuration, partitions, BitLocker, drive letters or deployment state.

## Harness version history

Versions 15–17 are summarised here. The detailed notes for versions 18–40 follow, newest first. For current behaviour see [the parser checks](#the-parser-self-test).

- **v15** added the `DesiredStateId` mirror and the Option S state-file parity check, aligned with production v44 patch 1's DSI change.
- **v16** reworked the output: colour-coded values, aligned tables, free-space thresholds, and the `Write-Diag` / `Write-KV` diagnostic helpers.
- **v17** aligned the harness's network behavior with production v44 patch 5: `$NetworkTimeoutSeconds = 15` on every network call, the zero-byte download check restored to match production's ordering, and a note added to `Test-VmdDrivers` explaining why the harness exercises drivers production would skip. The output format is unchanged from v16.

See the `.NOTES` block in `scripts\Test-WinRE.ps1` for the corresponding release notes.

### v40 changes

Both adjacent-production readers now return unavailable when `$PSScriptRoot` is empty, so pasted/selection invocation can SKIP dependent source diagnostics instead of throwing at `Join-Path`. Parser checks 18–20 retain their names but inspect executable AST contracts for the VHDX, storage-controller and VM-detection mirrors. A matching comment or an unrelated `-ErrorAction Stop` no longer satisfies those contracts. Isolated mutation fixtures exercise the checks without invoking the live repair pipeline.

Check 2 uses the shared labelled-location reader and strict parser instead of a separate root-only regex. It recognizes valid drive-letter, GLOBALROOT and volume-GUID paths with their full folders, and cannot accept an unrelated recovery-image field as the WinRE location. An absent or invalid native location while Enabled is a FAIL; an absent location while Disabled is a SKIP. The unresolved-target diagnostic prints the observed status without claiming that resolution failure proves WinRE is unregistered.

The mirror policy explicitly documents omission of production's DryRun-only download/extraction branches. Check 22 now exercises the vulnerable `Math.Max` form with both positive and negative Int64 variables, alongside the independent safe shrink and extend calculations. Casting directly inside the method call changes overload selection and would not reproduce the historical failure.

### v39 changes

Four changes, all downstream of the production v50 patch 4 cycle.

**1. Check 18 tightened.** The `Test-NativeBootVirtualTopology` source-level mirror-binding assertion now requires the specific `Get-Disk -ErrorAction Stop` enumeration **and** its `Where-Object { $_.Number -ne $osDisk.Number }` filter, not just the presence of `-ErrorAction Stop` anywhere in the function. The prior form would have passed even if `-ErrorAction Stop` moved to an unrelated command in the same function.

**2. Check 21 added (source-pattern).** Asserts that `Get-PartitionPlan` contains the Int64-safe `-gt` comparison form (`} elseif ($osSize -gt $plannedOSSize) {` and `} elseif ($plannedOSSize -gt $osSize) {`) and does not contain the vulnerable `[Math]::Max(0, ...)` pattern. Guards against reintroduction of the v50 patch 4 Int32 overflow fix: the Surface Pro 3, 2026-10-16 field failure where the vulnerable `[Math]::Max(0, ...)` form threw on a ~4.9 GB extend delta and every subsequent invocation crashed identically. SKIP when `WinRE.ps1` is not adjacent.

**3. Check 22 added (behavioral).** Reproduces both the safe shrink and safe extend forms with a delta of 3,000,000,000 bytes (greater than `Int32.MaxValue`) and confirms the correct value is returned without throwing; separately confirms the vulnerable `Math.Max` form still throws on the same input. Complementary to check 21: catches an off-by-one or wrong-direction rewrite that would still match check 21's source pattern. The behavioral check does not read `WinRE.ps1`, so it does not SKIP on source absence.

**4. Menu title and startup `Rule` bumped 38 -> 39.**

The parser self-test count moves from twenty-one to twenty-three with the two new checks.

### v38 changes

Three changes, all affecting the harness's own behaviour rather than its mirrors of production.

**1. Run logging added.** Every `Say` / `Rule` / `Write-Diag` / `Write-KV` / `Write-WarningBanner` call and every `Record` call now appends a line to `%TEMP%\WinRE-TestHarness.log` in addition to its console output. The log captures the full narrative of the run, including every parser self-test result via `Record`, so an operator or CI consumer can review the run after the console output has scrolled off. The log is overwritten at the start of each run and its path is announced at startup via a `Say` line.

The log lives under `%TEMP%` rather than `$TestDir` because NonInteractive mode (and interactive mode with the default cleanup answer) deletes `$TestDir` at exit; a log inside `$TestDir` would be destroyed with it and would be unavailable for post-run triage. If `$env:TEMP` is not set, the log is not created; every `Write-Log` call is a no-op and the harness continues without it.

**2. `-NonInteractive` now runs the parser self-test.** Before v38, NonInteractive ran only `Invoke-AllRelevant` (the download/extraction tests) and never invoked `Show-SystemDiagnostic`, so the parser self-test - including the source-level mirror-binding assertions 18, 19, and 20 that were added specifically to catch production mirror drift - was not exercised by CI. A future production edit that dropped one of the asserted shapes would have passed CI silently. NonInteractive now runs `Show-SystemDiagnostic` first, then `Invoke-AllRelevant`, then the summary and cleanup. The v25 changelog promise ("CI and cron consumers can now treat the harness as a regression gate") is now honored in full.

**3. Menu title and startup `Rule` bumped 37 -> 38.**

The parser self-test count remains at twenty-one - v38 adds no new checks.

### v37 changes

Three changes, all downstream of the production v50 patch 2 cycle.

**1. Empty-metadata fail-closed guard added to the `Test-RunningInVirtualMachine` mirror.** Production v50 patch 2 treats a `Win32_ComputerSystem` query that succeeds but returns empty or whitespace-only Manufacturer and Model fields as indeterminate and returns `$null`; without that guard, the empty string falls through to the signature scan, matches nothing, and is classified as a physical machine. The harness mirror lacked the guard, so on such a machine the Option 1 sweep-suppression preview would have reported `physical (sweep runs)` while production would have reported `indeterminate (sweep suppressed)`. v37 closes that mirror gap: the harness mirror now returns `$null` on empty metadata, matching production's behavior.

**2. Check 20 extended with an assertion that binds the guard.** Before v37, check 20 verified the ten hypervisor signatures, the fail-closed `$null` return, the `Win32_ComputerSystem` query source, and the combined-string construction — but not the guard that makes the `$null` return reachable for the empty-metadata case. A future production edit that dropped the guard would have passed check 20 silently. v37 adds an `IsNullOrWhiteSpace` assertion to close that hole.

**3. Menu title and startup `Rule` bumped 36 -> 37.**

The parser self-test count remains at twenty-one — v37 extends check 20's assertion without adding a new check.

### v36 changes

Five changes, all downstream of the production v50 patch 2 cycle.

**1. Closed a diagnostic gap exposed by v50 patch 2's hypervisor-suppression boundary.** The harness now mirrors production's `Test-RunningInVirtualMachine` and adds a "Non-OS sweep suppression preview" section to Option 1. The preview reports the hypervisor-detection verdict (`guest`, `physical`, or `indeterminate`) that production's `Remove-StrayRecoveryPartitions` will reach, and lists every non-OS recovery partition with its disposition under the sweep's deletion rules (`WOULD DELETE` / `WOULD PRESERVE` / `WOULD SKIP`, with a one-line reason). The operator can now see, before running production, whether the sweep will run and what it would target.

**2. Added source-level mirror-binding assertion check 20.** Reads production's `Test-RunningInVirtualMachine` and verifies the ten hypervisor signatures, the fail-closed `$null` return, the `Win32_ComputerSystem` query source, and the combined-string construction. Catches the same mirror-drift class that checks 18 and 19 guard against. SKIP when `WinRE.ps1` is not adjacent.

**3. Added `Test-RunningInVirtualMachine` to the "Mirrored from production" list in `.DESCRIPTION`.**

**4. No `$ProductionScriptVersion` bump is needed for v50 patch 2.** Production's `$ScriptVersion` remains 50 across the patch-level bump (only `$ScriptPatchLevel` moves 1 -> 2), and the harness reads the value directly from the adjacent `WinRE.ps1` via `Get-ProductionScriptVersion`, so the DSI mirror remains correct.

**5. Menu title and startup `Rule` bumped 35 -> 36.**

The parser self-test count moves from twenty to twenty-one with the new check 20.

### v35 changes

Two changes, both affecting the interactive cleanup path.

**1. Interactive cleanup prompt inverted.** v34 shipped the cleanup prompt as `Keep test artifacts in $TestDir → (y/N)` with `y`=keep and `N`=delete. The `y`-as-keep semantics were the reverse of what most operators read ("y to cleanup"), and an operator who answered `y` expecting deletion got the opposite: the keep branch returned before `Remove-EmptyTestParent` ran, so neither `$TestDir` nor its parent was removed. The prompt now reads `Delete test artifacts from $TestDir → (Y/n)` with `y`=delete (default) and `n`=keep. Empty input still deletes. The `-Keep` switch still short-circuits to keep, and the pre-existing-non-empty refusal is unchanged.

**2. Menu title and startup `Rule` bumped 34 -> 35.**

The parser self-test count remains at twenty — v35 adds no new checks.

### v34 changes

Two changes: `Remove-EmptyTestParent` mirroring production's v50 `Remove-EmptyWorkspaceParent` invariant, and a menu-title and `Rule` bump.

**1. Added `Remove-EmptyTestParent`.** After `Invoke-HarnessCleanup` removes `$TestDir`, the parent directory (typically `C:\Temp` for the default path) is checked and removed if and only if its leaf name is exactly `Temp`, it is completely empty, and it is not a drive root. Before this change the harness removed `$TestDir` recursively but left an empty `C:\Temp` behind on a machine where the harness had created `C:\Temp` itself. Removal is attempted via `Remove-Item` with a `[System.IO.Directory]::Delete` fallback for provider-layer disagreements, then verified: if the directory still exists afterward (typically because another process holds a handle, or because the invoking session's working directory is inside it), a WARN is logged and the directory is left in place. A user-supplied `-TestDir` whose parent is not named `Temp` (for example `C:\Users\Me\Desktop`) is therefore never touched.

**2. Menu title and startup `Rule` bumped 33 -> 34.**

The parser self-test count remains at twenty — v34 adds no new checks.

### v33 changes

Two changes: two source-level mirror-binding assertions added to the parser self-test, and a menu-title and `Rule` bump.

**1. Added two source-level mirror-binding assertions (checks 18 and 19).**

- **Check 18** verifies that production's `Test-NativeBootVirtualTopology` retains the v49 patch 2 fail-closed shape: the unfiltered `Get-Disk` enumeration uses `-ErrorAction Stop`, the gate sets `IsNativeBootVirtual = $true` on the corresponding catch path, and the indeterminate-topology reason text is present.
- **Check 19** verifies that production's `Get-StorageControllerDevices` retains the mirror contract that check 17's harness-side test depends on: the unary-comma return (`return ,$result`) and both software-device filter regexes (`{GUID}\` and `SWD\`).
- Both checks read the adjacent `WinRE.ps1` and SKIP when it is not present. Neither is a mirror; they are invariant-level guards against the mirror-drift class the `.DESCRIPTION` names as a defect.

**2. Menu title and startup `Rule` bumped 32 -> 33.**

The parser self-test count moves from eighteen to twenty with the two new checks.

### v32 changes

Three changes, all defensive or documentation-only.

**1. `Record`'s `-Ok` parameter hardened with an explicit default.** The parameter previously had no default and was not marked mandatory, so a future call site writing `Record <name> -State <state>` without `-Ok` would have silently bound `$Ok = $false`. The behavior was already correct (when `-State` is supplied it is authoritative), so the change is defensive only: it makes the implicit default explicit. No observable behavior change; every current call site supplies `-Ok`.

**2. Design note added to `Get-DriverManifest`'s header.** Explains why the function is called afresh by each of the four interactive entry points that need the manifest (Options 1, 2, 9, and S) rather than caching the result across the session. The choice is deliberate: production fetches once in `Main` and passes the manifest down, so there is no production function to mirror that would hold a cache; and a cached manifest would hide a mid-session network failure from a later entry point. Documentation only.

**3. Menu title and startup `Rule` bumped 31 -> 32.**

The parser self-test count remains at eighteen — v32 adds no new checks.

### v31 changes

Four changes, all downstream of the v31 cycle.

**1. Mirror-discipline principle documented in `.DESCRIPTION`.** Every function named in the "Mirrored from production" list above, and every function under a "based on WinRE.ps1" section header, matches its production counterpart line-for-line in logic and functional calls. The only permitted differences are: (a) the log sink (`Say` vs `Write-Log`); (b) diagnostics layered around the mirror (observational, no control-flow change); (c) an explicit, documented functional difference; (d) an output-shape-aligned helper whose implementation may differ (`Get-ThisMachineProfile`, `Get-HarnessPartitionRef`). Any deviation outside these four is a mirror gap and is treated as a defect.

**2. Mirror-gap correction: `Invoke-CabExtraction`'s 7-Zip argument list.** The harness was missing `-w"$DestinationDir"`, which production passes. Without it 7-Zip uses the process's current directory for temporary files rather than the extraction destination. Not a functional defect in practice, but a genuine divergence from production that the newly-documented mirror discipline names as a defect class.

**3. Parser self-test failure output enriched for the two English-language-dependent regexes.** Check 1 (reagentc status, matching "Enabled"/"Disabled") and check 2b (reagentc Windows RE Version, anchored on the label "Windows RE Version:") now report the current OS locale and a two-cause hypothesis on a non-match: structural reagentc format drift, or a non-English OS. The recorded test result (FAIL) is unchanged; the added output is observational.

**4. Menu title and startup `Rule` bumped 30 -> 31.**

The parser self-test count remains at eighteen — v31 adds no new checks.

### v30 changes

Four changes, all downstream of the v49 patch 2 cycle.

**1. `Get-StorageControllerDevices` mirror corrected.** The harness's copy of the function carried the same defect as production's — `return @($result)` collapsed an empty result to `$null`, so the caller in the Option 1 diagnostic mis-reported "INDETERMINATE (PnP enumeration failed)" for a successfully-empty enumeration, and the parser self-test at check 17 recorded FAIL instead of the intended SKIP. Both sites now use `return ,$result` and reach their intended branches.

**2. `Say` line for filtered software/virtual devices.** The harness now emits a `Say` line when a software or virtual storage device is filtered out of the SCSIAdapter-class enumeration, similar to production's equivalent line but without production's `Storage applicability: ` prefix. Previously the harness dropped filtered devices silently, so an operator comparing the harness's controller list against their own `Get-PnpDevice -Query` had no visible explanation for the difference.

**3. NonInteractive exit-code effect documented.** On a machine whose SCSIAdapter-class enumeration legitimately returns zero devices, check 17 now records SKIP instead of FAIL, so `-NonInteractive` returns exit code 0 for that case.

**4. Menu title and startup `Rule` bumped 29 -> 30.**

The parser self-test count remains at eighteen — v30 adds no new checks.

### v29 changes

Two changes, both closing the version-drift family that has required a manual `$ProductionScriptVersion` bump on five releases across the family (v21, v22, v23, v27, v28).

**1. Read the version from the adjacent production script.** `Get-ProductionScriptVersion` reads the `$ScriptVersion` assignment. If the value is unavailable, `Get-DesiredStateId` returns `$null` and Option S records SKIP. The parser self-test passes versions 44 and 43 explicitly to check version sensitivity.

**2. Menu title and startup `Rule` bumped 28 -> 29.**

The parser self-test count remains at eighteen — v29 adds no new checks.

### v28 changes

Six changes, all downstream of the v49 cycle.

- **`$ProductionScriptVersion` default bumped 48 -> 49.** The harness's `Get-DesiredStateId` mirror carries this default to track production's `$ScriptVersion`. Left at 48 it would report a false `DSI MISMATCH` for every state file v49 production writes, the same class of drift the earlier bumps corrected. This is the fifth correction in the same family (v21, v22, v23, v27, v28).
- **`Get-StorageControllerDevices` mirror added.** Enumerates present SCSIAdapter-class devices and extracts the union of `HardwareID`, `CompatibleID`, and the `InstanceId` prefix up to the last backslash. Software and virtual controllers (`InstanceId` starting with `{GUID}\` or `SWD\`) are skipped, mirroring production's software-device filter. The mirror is used by the Option 1 VMD diagnostic and verified by the new parser self-test (Check 17).
- **New VMD diagnostic section added to Option 1.** The section enumerates the machine's controllers (friendly name, InstanceId, and the union of IDs), then the manifest's VMD patterns, then the match verdict, then an advisory when VMD presence is false but SCSIAdapter-class devices are present. The advisory names the exact ASUS-incident shape: a controller that exists on the machine and does not match any manifest VMD pattern.
- **New parser self-test check (Check 17) for the `Get-StorageControllerDevices` shape.** The three possible outcomes are handled distinctly: a NULL return (an indeterminate PnP enumeration) records FAIL, an empty array records SKIP (legitimate on some VMs), and a populated array is verified to have objects each carrying `FriendlyName`, `InstanceId`, and `Ids`.

Additionally, stale "v48" references in the architecture warning and the `Get-DesiredStateId` header comment were rewritten version-agnostically (they now say "production" rather than "production v48"); the over-indented `try {` in the `Compare-WimServicingMetadata` self-test was fixed; and the menu title and startup `Rule` were bumped to v28.

The parser self-test count moves from seventeen checks to eighteen with the `Get-StorageControllerDevices` check.

### v27 changes

Four changes, all downstream of the v48 patch 1 cycle.

- **`$ProductionScriptVersion` default bumped 47 -> 48.** The harness's `Get-DesiredStateId` mirror carries this default to track production's `$ScriptVersion`. Left at 47 it would report a false `DSI MISMATCH` for every state file v48 production writes, the same class of drift the earlier bumps corrected.
- **`Get-LocalInputsId` mirror added** and displayed in `Show-StateFileParity` alongside the computed and stored values. Production writes `LocalInputsId` to the state file and consults it on offline fallback; the harness surfaces a mismatch before it surprises an operator.
- **`Test-PlanAdjacencyReadOnly` now mirrors v48's intervening-anchor handling.** The Option 1 Plan adjacency preview detects the anchor, validates it against the same read-only rules production uses, and reports either acceptance (with the anchor identity) or rejection (with the specific anchor failure). Before this change the preview reported the `C: | D: | Recovery` layout as either OK or as an unconditional rejection that v48 production no longer produces when the anchor validates.
- **`Architecture` added to `Get-ThisMachineProfile`** and displayed in the System Diagnostic with a red banner when the value is anything other than `x64`. This surfaces production's v48 architecture-gate refusal on the harness side before an operator runs production on a non-x64 host.

The parser self-test count is unchanged from v25 (seventeen checks).

### v26 changes

One diagnostic addition, downstream of the production v47 patch 3 plan-rejection enrichment.

**Plan adjacency preview.** Option 1 now runs a read-only mirror of the geometric and partition-identity subset of production's `Get-PartitionPlan` rejection checks against the current layout. On a clean layout the section prints two green lines confirming the layout would not be rejected on the checks evaluated; on a separated-recovery or oversized-recovery layout it prints the enriched rejection reason(s) that production would log. The preview does not compute a bucket size or a planned extent, so the rejections related to planned-extent sizing are not evaluated. A clean preview is not a claim that the full plan would succeed, and the section says so explicitly. A new `Get-HarnessPartitionRef` helper renders a partition the same way production's `Format-PartitionRef` does.

The parser self-test count is unchanged. The preview is diagnostic and does not record a PASS/FAIL/SKIP result.

### v25 changes

Six functional changes, one menu bump, and one comment set, all downstream of the production v47 patch 3 cycle. See the [v47 patch 3](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/CHANGELOG.md) entry for the full context.

- `Remove-WindowsDriver` added to the DISM cmdlet availability check.
- `BusType` added to the `Get-Disk` shape check.
- `-NonInteractive` exits non-zero when any FAIL result is recorded.
- `Test-OemMaps` only calls `Get-LenovoWinPEPack` on Lenovo hardware.
- `Compare-WimServicingMetadata` mirror and eight-case regression self-test added - a new parser self-test check.
- Option S DSI-mismatch detail sentence names all seven `DesiredStateId` components.
- Menu title and startup `Rule` bumped 24 → 25.
- Comment-only clarifications in the classifier (`RECOVERY-ON-SECONDARY` marked harness-only), `Get-DesiredStateId` (DSI-component-mirror discipline note), and `.DESCRIPTION` (the harness's `Write-Host` usage exception).

The parser self-test count moved from sixteen to seventeen with the `Compare-WimServicingMetadata` check.

### v24 changes

Two changes, both downstream of the v47 patch 2 cycle.

**1. The active-WIM diagnostic probe now matches production's dual-path resolver.** The prior code constructed `<registered-location>\Recovery\WindowsRE\winre.wim` unconditionally. That path is correct when `reagentc /info` returns a partition root, but doubles the path when it returns `...\Recovery\WindowsRE` (producing `...\Recovery\WindowsRE\Recovery\WindowsRE\winre.wim` and reporting the active WIM as missing when it is present). Production handles both forms via `Ensure-RecoveryPartitionAccess`, which returns a drive root or the subpath depending on which form the registered location was in. The harness now probes both forms in order (`<location>\Recovery\WindowsRE\winre.wim`, then `<location>\winre.wim`) and uses the first that resolves to a readable file.

**2. `Get-ThisMachineProfile` trims `Win32_ComputerSystemProduct.Version`.** Mirrors production's `Get-HardwareObject` change in v47 patch 2. Some vendors pad the field with trailing whitespace (observed: ASUS sets it to `"1.0 "`); without trimming, the harness's DSI mirror could compute a different `HW` component than production on such machines, causing a false Option-S mismatch.

### v23 changes

Three changes, all downstream of the v47 patch 1 cycle.

**1. `$ProductionScriptVersion` default bumped 46 → 47.** The harness's `Get-DesiredStateId` mirror carries this default to track production's `$ScriptVersion`. Left at 46 it would report a false `DSI MISMATCH` for every state file v47 production writes, exactly the drift v21 and v22 corrected for earlier bumps. The parameter-header comment continues to name the tracking rule. The harness's own parser self-test (Check 15) still deliberately passes 44 and 43 to prove version-sensitivity; those values are unchanged.

**2. `Show-StateFileParity` now displays `DeployedWinREMetadata`.** The state file's DISM servicing metadata anchor (v47 patch 1's `DeployedWinREMetadata` field, in `<Version>|<SPBuild>` form) renders in the parity output alongside `PendingReboot`, `LastEnableResult`, `EnableFailureAttempts`, and `RepairAttempts`. When present, it renders green. When absent (a v46-or-earlier state file), it renders yellow with a note that production v47 will force a rebuild on the next run because the drift detector has no anchor to compare against. Purely diagnostic; no production decision depends on the harness reading this field.

**3. Harness version string bumped 22 → 23** in the menu title and the startup Rule.

### v22 changes

Three changes, all downstream of the v46 patch 2 cycle.

**1. Mirrored production v46 patch 2's `Get-WinREState` version parsing.** The harness's `Get-WinREState` now extracts `Windows RE Version` from `reagentc /info` and returns it as `Version`. The parsed-state block in Option 1 reports the value alongside `Status` and `Location`, and a new "Build numbers" section renders the registered WinRE version, the active WIM build, and (when present) the backup WIM build at `C:\Recovery\WindowsRE\winre.wim`. This answers the operator's question "what builds are we about to replace?" before any destructive operation.

**2. New parser self-test check for the version regex.** `Parser: reagentc version` reports `[OK]` when the version line matches, `[FAIL]` when WinRE is Enabled and the line is missing, and `[SKIP]` when WinRE is Disabled or reagentc suppressed the line. The self-test total moves from fifteen checks to sixteen. The check mirrors production v46 patch 2's extraction logic: if the regex fails on a machine where WinRE is Enabled, the production log's `WinRE ... Version:` line will read `unknown`, which is a signal that the reagentc output format has shifted under both the harness and production.

**3. `$ProductionScriptVersion` default bumped 45 → 46.** The harness's `Get-DesiredStateId` mirror carries this default to track production's `$ScriptVersion`. Left at 45 it would report a false `DSI MISMATCH` for every state file v46 production writes, exactly the drift v21 corrected for the 44 → 45 case. The parameter-header comment continues to name the tracking rule. The harness's own parser self-test (Check 15) still deliberately passes 44 and 43 to prove version-sensitivity; those values are unchanged.

### v21 changes

Two changes. This was a standalone harness correction not tied to a production release.

**1. DSI-mirror drift corrected.** The harness's `Get-DesiredStateId` mirror carried `[int]$ProductionScriptVersion = 44`, while production v45 patch 1 ships `$ScriptVersion = 45`. Because the harness computes the same seven-field recipe production does, its default was one version behind, and every comparison against a v45-written state file returned `DSI MISMATCH — production will treat the state file as stale` for a state file that production would actually accept. The default is now `45`, and the parameter-header comment names the version boundary explicitly: this default must be bumped whenever production's `$ScriptVersion` is bumped. The harness's own parser self-test (Check 15) still deliberately passes 44 and 43 to prove version-sensitivity; those values are unchanged.

**2. `Show-StateFileParity` displays the state file's `RepairAttempts` field.** The v44 patch 6 state file carries `RepairAttempts` alongside `PendingReboot`, `LastEnableResult`, and `EnableFailureAttempts`; the harness's parity display previously listed the other three but not this one. Purely additive; no existing display line changed.

### v20 changes

Two changes.

**1. The active-location classifier requires a type-coded partition on the OS disk for the DEDICATED verdict.** Mirrors production's active-location classifier change (patch 3 of the v44 patch 7 cycle). The previous harness logic computed a single `$isRec` flag from `GptType`-or-`MbrType`, and if that was `$false` it fell back to a `Get-Volume -Partition` label check that promoted a label-only match to `$isRec = $true`. The classifier now computes `$isTypedRecovery` and `$isLabelRecovery` separately, and the branches report:

- **`DEDICATED`** — the location resolves to a **type-coded** recovery partition on the OS disk (GPT recovery GUID `{de94bba4-06d1-4d40-a16a-bfd50179d6ac}` or MBR type `0x27`). The verdict text now reads `DEDICATED (WinRE on type-coded recovery partition on the OS disk)`.
- **`OS-FALLBACK`** — the location resolves to the OS partition.
- **`RECOVERY-ON-SECONDARY`** — type-coded but on a non-OS disk (production forces a full rebuild).
- **`LABEL-ONLY`** — on the OS disk with a `Recovery`/`WINRE` label but no matching type code. Production does **not** treat this as DEDICATED; the fast path's count also excludes it, so production converges on the full-update path instead of the fast path.
- **`UNEXPECTED`** — neither of the above.

The `LABEL-ONLY` verdict is new in v20. Before v20, a machine whose reagentc-registered WinRE location was a Basic Data partition labelled "Recovery" would have been reported as `DEDICATED` by the harness, while production would have taken the full-update path. This was a false positive that could have misled a field engineer. Production's final-verification classifier (patch 4 of the v44 patch 7 cycle) has no direct harness equivalent and is not claimed; the harness classifies the reagentc-registered location, which is the active-location decision point.

**2. Menu box alignment fixed.** The menu box's border is 66 columns wide interior (plus the two border characters and two leading spaces). The three content rows — title, working directory, and detected — were each padded to values that did not equal `interior width minus the leading space`, so the closing border character was misaligned on two of the three rows. All three rows now pad their content to exactly 65 columns, truncating with an ellipsis if content overflows. Purely cosmetic; no functional change.

The output format for every other section is unchanged from v16.

### v19 changes

Two Option S corrections.

1. **Option S reports `SKIP` (not `PASS`) when the state file is absent and the VMD query is indeterminate.** Before v19, `Show-StateFileParity` checked for the state file's existence before consulting the VMD query result, and returned `PASS` with detail `no state file (rebuild expected)` whenever the file was missing. That was correct when VMD presence was determinable, but wrong when the VMD query had failed: production defers the entire run with `EXIT_WARNING` in that case rather than taking the full-update path, and the harness's `PASS` disagreed with what a live run would do. The missing-state-file branch now checks `$vmdQueryOk` and records `SKIP` with detail `No state file; VMD query indeterminate`. The existing `INDETERMINATE` / `SKIP` handling for the state-file-present case is unchanged.
2. **Option S wording clarified.** The header now reads "does the stored DesiredStateId match current inputs? This is not a full-flow simulation." The DSI MATCH verdict reads "the stored deployment ID matches current inputs" followed by a note that production separately evaluates WinRE state/location, recovery-partition count, active WIM hash, pending-reboot/repair state, BitLocker, and other startup/flow gates before deciding what to do. The prior wording — "production will accept the state file" — implied that DSI equality alone was sufficient.

### v18 changes

v18 is a combined mirror of production v44 patch 6 and a set of harness-specific fixes. The mirror changes keep the harness's outputs in lockstep with production's actual behavior; the harness-specific fixes close issues that the harness's own review surfaced.

Mirror of production v44 patch 6:

1. **VMD query-failure handling.** Options 1 and S now treat a PnP enumeration error as an indeterminate result rather than absence. Option 1's VMD hardware presence section reports `INDETERMINATE` with the enumeration error message. Option S records `SKIP` in the results with reason `VMD query indeterminate` and prints an `INDETERMINATE` verdict instead of a DSI MATCH or DSI MISMATCH. Before v18, the harness could produce a "definitive" DSI that disagreed with what a live production run would compute, which is the opposite of what Option S is for.
2. **Lenovo map resolution status machine.** `Get-LenovoWinPEPack` in the harness now sets `$Script:LenovoPackResolution` to the same five states as production. `Test-OemMaps` distinguishes `malformed-entry` (red, marks the test failed) from `no-entry` (gray, informational), and treats `map-unavailable` (yellow, marks the test failed) separately from both.

Harness-specific fixes:

3. **`Get-DriverManifest` extracted as a shared helper.** Options 2, 9, and S now all use the same two-attempt / 2-second-sleep / WARN-log retry policy that production uses. Previously each option had its own fetch code, and they had drifted from each other and from production.
4. **Cleanup footgun closed.** The harness refuses to delete `$TestDir` on exit when the directory pre-existed the run and already contained entries. The pre-existing state is captured before any directory work. This prevents `Remove-Item $TestDir -Recurse -Force` from wiping a user-supplied path like `C:\Users\Me\Desktop`.
5. **Stale extraction destinations are cleared before each extraction.** Applies to `Invoke-VendorExtraction`, `Invoke-CabExtraction`, and the GitHub base-WIM test's working directory. Before v18, a stale INF file left by an earlier run could satisfy a failed extraction's INF-count success check. The Lenovo "non-zero exit but INFs present" branch was the sharpest case: it treats an INF-count greater than zero as success regardless of the extractor's exit code, so a stale INF could mask a genuine extraction failure.
6. **`Test-VmdDrivers` records SKIP (not PASS) when the Intel CPU generation cannot be parsed.** Driver applicability was not evaluated in that case, so a PASS would misrepresent what the harness actually checked. The raw CPU string is logged so the parser can be extended. The result detail reads `Intel CPU generation could not be parsed`.

Five new parser self-test checks (see "The parser self-test" below):

7. **DISM cmdlet availability.** Verifies `Mount-WindowsImage`, `Dismount-WindowsImage`, `Get-WindowsImage`, `Add-WindowsDriver`, and `Get-WindowsDriver` are all present. Production hard-depends on all five; a missing cmdlet would only be discovered at injection time.
8. **`Get-Disk` shape.** Verifies `Number`, `FriendlyName`, `PartitionStyle`, `Size`, `BootFromDisk`, `IsSystem`, and `IsBoot` are present.
9. **`Get-Volume` shape.** Verifies `DriveLetter`, `FileSystemLabel`, `FileSystem`, `Size`, `SizeRemaining`, `DriveType`, `HealthStatus`, and `UniqueId` are present.
10. **CPU-generation parser regression table.** Fourteen cases spanning 11th, 12th, 13th Gen, Core, Core Ultra, AMD, Celeron, Pentium, Xeon, and Atom CPU strings. Catches a Windows update or firmware rename that changes `Win32_Processor.Name` in a way that would silently desynchronise `DesiredStateId`.
11. **`DesiredStateId` determinism and input sensitivity.** Same inputs must hash identically; flipping VMD presence must change the hash; flipping `ProductionScriptVersion` must change the hash; the output must be 64 hex characters. A silent change to the DSI recipe would be caught before it desynchronised every deployed state file.

Cosmetic fixes:

12. **`Write-KV` overflow handling.** A key at or past `$KeyWidth` now gets a separating space before its value. Previously, `Manifest VMD device IDs` (23 chars, one over the 22-char key column) rendered flush against the value.
13. **Harness `.NOTES` block count "Four" → "Five"** for the count of future-proofing checks (the v18 harness `.NOTES` block miscounted).
14. **Harness `.NOTES` block wording "in the detail" → "in the log line"** for the `Test-VmdDrivers` SKIP path (the raw CPU string is logged via `Say`, not recorded in `Record -Detail`).

The output format is unchanged from v16 in every respect except the new colour tagging for the v18 checks, the five new parser self-test lines, and the new `INDETERMINATE` verdict colouring in Option S.

## Related documents

- [Architecture](architecture.md) explains how Repair orders its work and limits the interval when the recovery route is unavailable.
- [Contributing](https://github.com/ArthurJDurand/WinRE-Manager/blob/main/CONTRIBUTING.md) describes the evidence required for changes to the destructive sequence.
- [troubleshooting.md](troubleshooting.md) — how to use the diagnostic output to diagnose a failure, including the BitLocker hazard, VMD-query-indeterminate, and target-partition recovery procedures, plus the compound signature of the post-deletion corner.
- [deployment.md](deployment.md) — the deployment-time translation of the four invariants, the Audit Mode precondition for production deployment, and the one-instance-per-machine program lock.
- [driver-injection.md](driver-injection.md) — what the injection tests are actually testing, including the v49 source-ownership classification and never-downgrade check.
- [state-and-idempotency.md](state-and-idempotency.md) — the `DesiredStateId` composition that Option S recomputes, the deferral marker's relationship to the deployment identity, and the offline fallback's residual risk.
- [recovery-partition.md](recovery-partition.md) — the full partition lifecycle that the v45 destructive-path regression tests exercise.
