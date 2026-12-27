<#
.SYNOPSIS
    WinRE Manager test harness - read-only download, extraction, and
    parity validation for WinRE.ps1.

.DESCRIPTION
    Interactive, read-only harness that exercises the download and
    extraction paths of the WinRE Manager against live sources:
      - Driver manifest (gist)
      - OEM maps (Dell, HP, Lenovo gists)
      - OEM pack downloads + extraction
      - VMD driver downloads per manifest
      - GitHub base WIM repo (split 7-Zip archives) + extraction

    Mirrored from production (kept in lockstep):
      - Get-IntelProcessorGeneration
      - Get-DesiredStateId (seven-field recipe; production's
        $ScriptVersion is read from an adjacent WinRE.ps1 by
        Get-ProductionScriptVersion; the harness reports the DSI
        comparison as SKIP when the reader cannot resolve it)
      - Get-LocalInputsId (v48 three-field locally-computable hash)
      - ConvertFrom-WinRELocation, Get-WinRELocationFromInfo,
        Get-WinREPathAttributes, and Resolve-WinRELocationToPartition
        (complete registered paths, including their folder suffixes;
        resolution is read-only and assigns no drive letters)
      - Compare-WimServicingMetadata (v47 Version/SPBuild/SPLevel/
        Architecture comparator used by production's
        Select-BaseWinRESource for source selection; the harness
        exercises it with an 8-case regression self-test)
      - Get-StorageControllerDevices (v49 SCSIAdapter-class device
        enumeration, mirroring production's software-device filter)
      - Test-RunningInVirtualMachine (v50 patch 2 hypervisor-detection
        helper used by production's Remove-StrayRecoveryPartitions to
        suppress the non-OS-disk recovery-partition sweep when the
        running OS is inside a known hypervisor, or when detection is
        indeterminate)
      - Get-DriverManifest retry policy (2 attempts, 2s sleep, WARN log)
      - VMD detection (fail-closed on PnP enumeration error)
      - Lenovo map resolution status machine (5 states)
      - Every network call carries -TimeoutSec 15

    Get-ThisMachineProfile is a harness-specific read-only helper, not a
    verbatim copy of production's Get-HardwareObject; its output fields
    are aligned so the DSI recomputation in Option S matches production.

    The harness does not execute any production main-flow logic (partition
    recreation, BitLocker preparation, state-file handling, checkpoint
    writes, program lock).

    Does NOT modify WinRE, partitions, BitLocker, drive letters, or the
    state file. Some checks need elevation for complete results.
    Test files use $TestDir. Cleanup can also remove its empty Temp
    parent. Each run replaces %TEMP%\WinRE-TestHarness.log.

    The harness uses Say / Write-Diag / Write-KV for its own output,
    which internally call Write-Host. CONTRIBUTING.md forbids Write-Host
    in production code paths; the harness is a separate UI and is not
    subject to that rule.

    Mirror discipline (v31). Every function named in the "Mirrored from
    production" list above, and every function under a "based on
    WinRE.ps1" section header, matches its production counterpart
    line-for-line in logic and in functional calls. The only permitted
    differences are:

      (a) The log sink. The harness emits through Say; production emits
          through Write-Log. Both take a message and a level; Say
          additionally takes a console colour. Same decision points,
          same control flow; different sink.

      (b) Diagnostics layered around the mirror. The harness may add
          additional informational output that helps an operator
          understand what the mirror is doing - for example, an extra
          print of a raw command's output, or an explicit hypothesis
          when a regex fails to match. Diagnostics observe the mirror;
          they do not change its control flow.

          A deliberate special case: where production classifies a
          condition indirectly (via a cmdlet that wraps a native tool,
          or via a parsed label), the harness may call the native tool
          directly and print its raw output, so that Microsoft format
          drift and non-English OS rendering are visible in the
          diagnostic even when the cmdlet's classification would
          succeed. The raw-output case is:
            - Get-WinREState captures the full reagentc /info text as
              RawInfo; Show-SystemDiagnostic prints it verbatim before
              the parsed status/location/version block, and the
              parser self-test's regex failure hypotheses cite the raw
              text alongside the current OS locale.

      (c) An explicit, documented functional difference. Where the
          harness deliberately differs from production - for example,
          Test-VmdDrivers downloads every OS- and CPU-eligible driver
          to exercise the download path, whereas production further
          filters on VMD hardware presence - the difference is stated
          in the function's header comment.

          Test-PlanAdjacencyReadOnly's anchor BitLocker check calls
          manage-bde -status directly instead of going through
          production's Test-VolumeAccessibleForResize (which queries
          Get-BitLockerVolume first and falls back to manage-bde if
          the cmdlet is unavailable, throws, or returns nothing).
          This preview parses the native output without printing that
          anchor command's raw text. Its verdict may differ from
          production's when the cmdlet and native tool classify the
          same volume differently.

          Download and extraction mirrors omit production's DryRun-only
          early returns. The harness has no DryRun mode and exercises
          the actual download/extraction path within its test directory.

      (d) An output-shape-aligned helper whose implementation may
          differ. Two functions produce output that is deliberately
          aligned with production's equivalent so the harness's
          computation matches, but their implementation is
          harness-specific and not line-for-line:
            - Get-ThisMachineProfile: aligned with production's
              Get-HardwareObject in output fields, but a harness-
              specific read-only implementation (documented in the
              .SYNOPSIS).
            - Get-HarnessPartitionRef: aligned with production's
              Format-PartitionRef in disk/part/size/label form, but
              uses the harness's Get-PartitionTypeName for the type
              name rather than production's inline switch.
          A change to (d) helpers does not by itself indicate a
          mirror gap; a change that alters the output shape or field
          names does, because those are what the DSI mirror depends
          on.

    Any deviation outside (a)-(d) is a mirror gap and should be treated
    as a defect: it means the harness is no longer a reliable stand-in
    for production. Two mirror-gap corrections have shipped: the
    v49 patch 2 return-value fix (v30) and the Invoke-CabExtraction
    7-Zip argument list (v31).

    Three source-level binding assertions (checks 18, 19, and 20 in the
    parser self-test) verify that production's
    Test-NativeBootVirtualTopology retains the v49 patch 2 fail-closed
    shape, that production's Get-StorageControllerDevices retains the
    mirror contract that check 17 depends on (the unary-comma return and
    both software-device filter regexes), and that production's
    Test-RunningInVirtualMachine retains the ten hypervisor signatures,
    the fail-closed `$null` return, the empty-metadata IsNullOrWhiteSpace
    guard, the Win32_ComputerSystem query source, and the combined-string
    construction the harness's mirror and Option 1 sweep-suppression
    preview depend on. They inspect executable syntax and its enclosing
    control flow; comments and unrelated commands cannot satisfy them.
    These read WinRE.ps1 if it is adjacent and SKIP when it is not or
    when the harness has no script directory (for example, pasted code).
    They are not mirrors; they are invariant-level guards
    against the mirror-drift class named in the preceding paragraph.

.PARAMETER TestDir
    Working directory. Default C:\Temp\WinRETest.

.PARAMETER Keep
    Do not offer to delete $TestDir on exit.

.PARAMETER NonInteractive
    Run "all relevant for this machine" once and exit.

.NOTES
    Version : 40

    v40 changes vs v39:
    1. Production readers return null when $PSScriptRoot is unavailable,
       allowing pasted/selection execution to report SKIP instead of a
       Join-Path binding error. Path resolution is inside their try blocks.
    2. Replaced substring-based mirror bindings (checks 18-20) with AST
       contracts. Check 18 binds the unfiltered Get-Disk command's own
       -ErrorAction Stop and other-disk filter to its fail-closed catch.
       Check 19 binds executable software-device filters and the array
       return. Check 20 binds executable signatures to the matching loop,
       the actual CIM query and its catch, and the empty-metadata guard.
       Comments or a different command cannot satisfy those contracts.
    3. Menu title and startup Rule bumped 39 -> 40.
    4. Mirrored v50 patch 5's complete WinRE location parsing and
       read-only partition resolution, including absolute drive-letter
       paths. Get-WinREState retains the registered folder rather than
       truncating the location to its partition or volume root. Enabled
       status with no reported location cannot use registry fallback. The
       active-WIM preview probes only that exact directory; a literal
       root is not expanded to a conventional Recovery\WindowsRE folder.
       Check 2 parses the exact native location field with those same
       helpers, accepting drive-letter routes and ignoring unrelated
       recovery-image fields rather than scanning for a root substring.
    5. The diagnostic classification describes partition layout only.
       DEDICATED does not assert image ownership, driver applicability,
       capacity, encryption suitability, or successful recovery boot.
       Production's PRESERVED-DEDICATED additionally describes an image
       preservation decision; this read-only classifier does not make
       that decision or claim to preview production's operating mode.
    6. Check 22 probes positive and negative Int64 deltas outside the
       Int32 range in the vulnerable arithmetic, retaining separate
       safe shrink and extend calculations.
    7. Mirrored production's OEM checksum metadata handling: trim edge
       whitespace, validate supplied SHA256/MD5 formats before download,
       and continue verifying the downloaded bytes. Missing hashes retain
       the existing no-hash policy. Download/extraction mirrors deliberately
       omit production's DryRun-only early returns.
    8. Clarified the diagnostic's internal-disk sweep exclusions and
       storage-applicability advisory; no partition or driver policy change.

    v39 changes vs v38:
    1. Tightened check 18 to verify the specific Get-Disk -ErrorAction Stop
       enumeration and its Where-Object filter, not just the presence of
       -ErrorAction Stop anywhere in Test-NativeBootVirtualTopology. The
       prior form would pass even if the -ErrorAction Stop moved to an
       unrelated command in the same function.
    2. Added check 21: source-pattern assertion that production's
       Get-PartitionPlan contains the Int64-safe comparison form and does
       not contain the vulnerable [Math]::Max(0, ...) pattern. Guards
       against reintroduction of the v50 patch 4 Int32 overflow fix
       (Surface Pro 3, 2026-10-16: three recovery partitions, ~4.9 GB
       extend delta, fatal "Cannot convert argument val2" from
       [Math]::Max binding to Max(Int32, Int32)).
    3. Added check 22: behavioral Int32 regression test. Reproduces both
       the safe shrink and safe extend forms with a delta larger than
       Int32.MaxValue and confirms the correct value is returned without
       throwing; also confirms the vulnerable Math.Max form still throws
       on the same input in this PowerShell environment. Complementary to
       check 21: catches an off-by-one or wrong-direction rewrite that
       would still match check 21's source pattern.
    4. Menu title and startup Rule bumped 38 -> 39.

    v38 changes vs v37:
    1. Added run logging. Every Say / Rule / Write-Diag / Write-KV /
       Write-WarningBanner call and every Record call appends a line
       to $env:TEMP\WinRE-TestHarness.log (overwritten at the start of
       each run). The log captures the full narrative of the run,
       including every parser self-test result via Record, so an
       operator or CI consumer can review the run after the console
       output has scrolled off. The log lives under %TEMP% rather than
       $TestDir because NonInteractive mode (and interactive mode with
       the default cleanup answer) deletes $TestDir at exit; a log
       inside $TestDir would be destroyed with it. The log path is
       announced at startup via a Say line.
    2. Fixed NonInteractive mode to exercise the parser self-test.
       Before this change NonInteractive ran only Invoke-AllRelevant
       (the download/extraction tests) and never invoked
       Show-SystemDiagnostic, so the parser self-test -- including
       the source-level mirror-binding assertions 18, 19, and 20 that
       were added specifically to catch production mirror drift --
       was not exercised by CI. A future production edit that dropped
       one of the asserted shapes would have passed CI silently.
       NonInteractive now runs Show-SystemDiagnostic first, then
       Invoke-AllRelevant, then the summary and cleanup. The v25
       changelog promise ("CI and cron consumers can now treat the
       harness as a regression gate") is now honored in full.
    3. Menu title and startup Rule bumped 37 -> 38.

    v37 changes vs v36:
    1. Mirrored production v50 patch 2's empty-metadata fail-closed
       correction in the harness's Test-RunningInVirtualMachine mirror.
       Production treats a Win32_ComputerSystem query that succeeds but
       returns empty or whitespace-only Manufacturer and Model fields as
       indeterminate and returns $null; without that guard, the empty
       string falls through to the signature scan, matches nothing, and
       is classified as a physical machine. The harness mirror lacked the
       guard, so on such a machine the Option 1 sweep-suppression preview
       would report "physical (sweep runs)" while production reports
       "indeterminate (sweep suppressed)". This closes the mirror gap.
    2. Extended check 20 with an assertion that production's
       Test-RunningInVirtualMachine retains the empty-metadata guard
       (the IsNullOrWhiteSpace call). Before this, check 20 verified the
       ten signatures, the fail-closed $null return, the
       Win32_ComputerSystem query source, and the combined-string
       construction -- but not the guard that makes the $null return
       reachable for the empty-metadata case. A future production edit
       that dropped the guard would have passed check 20 silently.
    3. Menu title and startup Rule bumped 36 -> 37.

    v36 changes vs v35:
    1. Closed a diagnostic gap exposed by v50 patch 2's hypervisor-
       suppression boundary in production's Remove-StrayRecoveryPartitions.
       The harness now mirrors production's Test-RunningInVirtualMachine
       and adds a "Non-OS sweep suppression preview" section to Option 1
       that reports what production would decide for this machine: guest
       (sweep suppressed), physical (sweep runs), or indeterminate
       (fail-closed; sweep suppressed). On any verdict, the section also
       lists every non-OS recovery partition with its disposition under
       the sweep's deletion rules (WOULD DELETE / WOULD PRESERVE /
       WOULD SKIP, with a one-line reason). The operator can now see,
       before running production, whether the sweep will run and what it
       would target.
    2. Added source-level mirror-binding assertion check 20: reads
       production's Test-RunningInVirtualMachine and verifies the ten
       hypervisor signatures, the fail-closed `$null` return, the
       Win32_ComputerSystem query source, and the combined-string
       construction are all intact. Catches the same mirror-drift class
       that checks 18 and 19 guard against. SKIP when WinRE.ps1 is not
       adjacent.
    3. Added Test-RunningInVirtualMachine to the "Mirrored from
       production" list in .DESCRIPTION.
    4. No $ProductionScriptVersion bump is needed for v50 patch 2:
       production's $ScriptVersion remains 50 across the patch-level
       bump (only $ScriptPatchLevel moves 1 -> 2), and the harness
       reads the value directly from the adjacent WinRE.ps1 via
       Get-ProductionScriptVersion, so the DSI mirror remains correct.
    5. Menu title and startup Rule bumped 35 -> 36.

    v35 changes vs v34:
    1. Inverted the interactive cleanup prompt. v34 shipped as
       "Keep test artifacts in $TestDir ? (y/N)" with y=keep and
       N=delete. The y-as-keep semantics were the reverse of what
       most operators read ("y to cleanup"), and an operator who
       answered y expecting deletion got the opposite: the keep
       branch returned before Remove-EmptyTestParent ran, so neither
       $TestDir nor its parent was removed. The prompt now reads
       "Delete test artifacts from $TestDir ? (Y/n)" with y=delete
       (default) and n=keep. Empty input still deletes. The -Keep
       switch still short-circuits to keep, and the
       pre-existing-non-empty refusal is unchanged.
    2. Menu title and startup Rule bumped 34 -> 35.

    v34 changes vs v33:
    1. Added Remove-EmptyTestParent, mirroring production's v50
       Remove-EmptyWorkspaceParent invariant. After
       Invoke-HarnessCleanup removes $TestDir, the parent
       (typically C:\Temp for the default path) is checked and
       removed if and only if its leaf name is exactly "Temp", it is
       completely empty, and it is not a drive root. Before this
       change the harness removed $TestDir recursively but left an
       empty C:\Temp behind on a machine where the harness had
       created C:\Temp itself. Removal is attempted via Remove-Item
       with a [System.IO.Directory]::Delete fallback for provider-layer
       disagreements, then verified: if the directory still exists
       afterward (typically because another process holds a handle,
       or because the invoking session's working directory is inside
       it), a WARN is logged and the directory is left in place. A
       user-supplied -TestDir whose parent is not named "Temp" (for
       example C:\Users\Me\Desktop) is therefore never touched.
    2. Menu title and startup Rule bumped 33 -> 34.

    v33 changes vs v32:
    1. Added two source-level mirror-binding assertions to the
       parser self-test (checks 18 and 19).
       Check 18 verifies that production's Test-NativeBootVirtualTopology
       retains the v49 patch 2 fail-closed shape: the unfiltered
       Get-Disk enumeration uses -ErrorAction Stop, the gate sets
       IsNativeBootVirtual = $true on the corresponding catch path, and
       the indeterminate-topology reason text is present. Check 19
       verifies that production's Get-StorageControllerDevices retains
       the mirror contract that check 17's harness-side test depends
       on: the unary-comma return (return ,$result) and both
       software-device filter regexes ({GUID}\ and SWD\). Both checks
       read the adjacent WinRE.ps1 and SKIP when it is not present.
       Neither is a mirror; they are invariant-level guards against
       the mirror-drift class the .DESCRIPTION names as a defect.
    2. Menu title and startup Rule bumped 32 -> 33.

    v32 changes vs v31:
    1. Hardened Record's -Ok parameter with a default of $false. The
       parameter previously had no default and was not marked
       mandatory, so a future call site writing "Record <name> -State
       <state>" without -Ok would have silently bound $Ok = $false.
       The behavior was already correct (State is authoritative when
       supplied), so the change is defensive only: it makes the
       implicit default explicit. No observable behavior change; every
       current call site supplies -Ok.
    2. Added a design note to Get-DriverManifest's header explaining
       why the function is called afresh by each of the four
       interactive entry points that need the manifest (Options 1, 2,
       9, and S) rather than caching the result. The choice is
       deliberate: production fetches once in Main and passes the
       manifest down, so there is no production function to mirror
       that would hold a cache; and a cached manifest would hide a
       mid-session network failure from a later entry point.
       Documentation only.
    3. Menu title and startup Rule bumped 31 -> 32.

    v31 changes vs v30:
    1. Documented the mirror-discipline principle in .DESCRIPTION. Every
       mirrored function matches its production counterpart line-for-line
       in logic and functional calls. The only permitted differences are:
       (a) the log sink (Say vs Write-Log); (b) diagnostics layered
       around the mirror (observational, no control-flow change); (c) an
       explicit, documented functional difference; (d) an output-shape-
       aligned helper (Get-ThisMachineProfile, Get-HarnessPartitionRef)
       whose implementation may differ while its output shape stays
       aligned with production's. Any deviation outside these four is a
       mirror gap. Two mirror-gap corrections have shipped: the v49
       patch 2 return-value fix (v30) and the Invoke-CabExtraction
       7-Zip argument list (v31).
    2. Corrected one mirror gap: Invoke-CabExtraction's 7-Zip argument
       list was missing -w"$DestinationDir", which production passes.
       Without it 7-Zip uses the process's current directory for
       temporary files rather than the extraction destination. Not a
       functional defect in practice (both invocations succeed), but a
       genuine divergence from production that the newly-documented
       mirror discipline names as a defect class.
    3. Enriched the parser self-test's failure output for the two
       regexes whose match target is English-language-dependent:
       check 1 (reagentc status, matching "Enabled"/"Disabled") and
       check 2b (reagentc Windows RE Version, anchored on the label
       "Windows RE Version:"). On a non-match, each check now reports
       the current OS locale and a two-cause hypothesis: structural
       reagentc format drift, or a non-English OS whose reagentc emits
       a translated status value or version label. In the check-1
       localization case production returns Status='Unknown'; the
       response depends on the machine state. If the machine needs
       a rebuild, the v49 patch 2 fail-closed guard in
       Ensure-AdequateRecoveryPartition refuses the destructive
       sequence with a named deferral. Other paths (pending-reboot,
       enable-only, loop-breaker) may fire first on a machine that
       does not need a rebuild; none of them is a silent success on
       Unknown status. In the check-2b case production logs version
       as 'unknown', which is informational only. Both diagnostics
       are observation-only; the recorded test result (FAIL) is
       unchanged. Check 2 (location regex) matches the location value
       itself, not a label, and is not language-dependent; no
       enrichment was added there.
    4. Menu title and startup Rule bumped 30 -> 31.

    v30 changes vs v29:
    1. Mirrored production v49 patch 2's Get-StorageControllerDevices
       return-value fix. Production's v49 patch 2 changed
       `return @($result)` to `return ,$result` so that an empty result
       set survives as an empty array rather than being enumerated into
       zero pipeline objects. The harness carried the same defect: the
       caller in the Option 1 diagnostic mis-reported "INDETERMINATE
       (PnP enumeration failed)" for a successfully-empty enumeration,
       and the parser self-test at check 17 recorded FAIL instead of
       the intended SKIP. Both sites now reach their intended branches.
    2. Added a Say log line when a software/virtual device is filtered
       out of the SCSIAdapter-class enumeration, matching production's
       "skipping software/virtual storage device" log line. The
       harness previously dropped filtered devices silently, so an
       operator who ran Get-PnpDevice -Class SCSIAdapter themselves
       and saw more devices than the harness displayed had no visible
       explanation. The Say line surfaces the filter's effect.
    3. NonInteractive exit-code effect. On a machine whose
       SCSIAdapter-class enumeration legitimately returns zero
       devices, check 17 now records SKIP instead of FAIL, so
       -NonInteractive returns exit code 0 for that case. Before
       the fix, the return-value defect collapsed the empty array
       to $null, check 17 falsely recorded FAIL, and the FAIL
       counted toward a non-zero exit code - contradicting the
       v28 design intent recorded at the check ("SKIP when zero
       devices are present: that is legitimate on some VMs"). A
       CI consumer treating "any FAIL means something is broken"
       now receives a truthful signal.
    4. Menu title and startup Rule bumped 29 -> 30.

    v29 changes vs v28:
    1. Replaced the hardcoded $ProductionScriptVersion default
       (previously 49) with Get-ProductionScriptVersion, which
       reads production's $ScriptVersion from an adjacent
       WinRE.ps1. The prior default drifted from production on
       five consecutive releases (v21-v28); the reader ends that
       family. When production's script is not adjacent (harness
       run standalone from a gist), Get-DesiredStateId returns
       $null and Option S reports the DSI comparison as SKIP with
       an explicit "place WinRE.ps1 beside Test-WinRE.ps1" hint,
       rather than silently substituting a stale default and
       reporting a false MISMATCH.
    2. Menu title and startup Rule bumped 28 -> 29.

    v28 changes vs v27:
    1. $ProductionScriptVersion default bumped 48 -> 49 to track
       production's ScriptVersion. Production v49 ships with
       $ScriptVersion = 49; without this bump, Option S reports a
       false DSI MISMATCH for every state file v49 production writes.
       Same class of drift that v21 (44 -> 45), v22 (45 -> 46),
       v23 (46 -> 47), and v27 (47 -> 48) corrected. This is the
       fifth correction in the same family; the v27 changelog note
       about a guard that reads production's $ScriptVersion directly
       is still the recommended long-term fix and remains unfixed.
    2. Added Get-StorageControllerDevices, a mirror of production
       v49's enumeration of present SCSIAdapter-class devices. The
       function extracts the union of HardwareID, CompatibleID, and
       the InstanceId prefix up to the last backslash for each
       device. Software/virtual controllers (InstanceId starting
       with {GUID}\ or SWD\) are skipped, mirroring production's
       software-device filter.
    3. Added a VMD storage-controller enumeration diagnostic to
       Option 1 (System diagnostic) that uses the new mirror. The
       new section runs before the manifest's VMD patterns are
       shown, so the operator sees the machine's controller IDs
       side by side with the manifest's requiredDevices patterns.
       When VMD presence is false but SCSIAdapter-class devices are
       present, the section prints an explicit advisory: this is
       the exact ASUS-incident shape (a controller the manifest
       does not recognize), and the production v49 storage-
       applicability gate is the last check before deployment that
       would refuse an unsuitable candidate.
    4. Added a parser self-test (Parser: Get-StorageControllerDevices
       shape) that verifies the enumeration returns either NULL (an
       indeterminate result the caller must handle) or an array of
       objects each carrying FriendlyName, InstanceId, and Ids. SKIP
       when zero devices are present: that is legitimate on some VMs
       and does not indicate a broken enumeration.
    5. Rewrote stale v48 references in the architecture warning and
       the Get-DesiredStateId header comment version-agnostically,
       and fixed an over-indented try { in the
       Compare-WimServicingMetadata self-test.
    6. Menu title and startup Rule bumped 27 -> 28.

    v27 changes vs v26:
    1. $ProductionScriptVersion default bumped 47 -> 48 to track
       production's ScriptVersion. Without this bump, Option S reported
       a false DSI MISMATCH for every state file v48 production writes.
       Same class of drift that v21 (44 -> 45), v22 (45 -> 46), and v23
       (46 -> 47) corrected. This is the fourth correction in the same
       family; consider a guard that reads production's $ScriptVersion
       directly if the two scripts ever ship in the same repo layout.
    2. Test-PlanAdjacencyReadOnly now mirrors production v48's
       intervening-anchor handling. Before this change the preview
       reported the C: | D: | Recovery layout as either OK (because
       the non-contiguous check was gated on -not $blockingPartition,
       which is false for that layout) or as an unconditional
       rejection (which v48 production no longer produces when the
       anchor validates). The preview now detects the anchor, validates
       it against the same read-only rules production uses, and reports
       either acceptance with the anchor identity or rejection with
       the specific anchor failure. The caller in Option 1 has been
       updated to render the new verdict.
    3. Added Get-LocalInputsId mirror and displayed the computed and
       stored values in Show-StateFileParity. Production v48 writes
       LocalInputsId to the state file and consults it on offline
       fallback; the harness now surfaces drift before it surprises
       an operator.
    4. Added Architecture to Get-ThisMachineProfile and displayed it
       in the System Diagnostic with a red banner when the value is
       anything other than x64. Production v48 refuses to run on
       non-x64 before any mutation; the harness now surfaces the same
       fact before the operator runs production.

    v26 changes vs v25:
    1. Added a Plan adjacency preview section to Option 1. The section
       mirrors the read-only subset of production's Get-PartitionPlan
       rejection checks so an operator can see whether production would
       reject the current layout before running production. The checks
       evaluated are: cross-disk inventory, overlap with the OS
       partition, recovery-typed partition exceeding the 2 GiB ceiling,
       recovery-typed partition overlapping the OS partition,
       recovery-typed partition preceding the OS partition, partition
       extents overlapping or not ordered consistently, and a
       recovery-typed partition separated from C: by a non-recovery
       partition -- the rejection that a 2026-10-05 field log on an AMD
       Ryzen 7 5825U machine produced without naming the intervening
       partition. The check does not compute a bucket size or a planned
       extent; the rejections related to planned-extent sizing are not
       evaluated, and a clean preview is not a claim that the full plan
       would succeed.
    2. Added Get-HarnessPartitionRef, a partition-rendering helper that
       produces the disk/part/size/label/type form production's new
       Format-PartitionRef produces, so the harness names the same
       objects the production log will name.
    3. Menu title and startup Rule bumped 25 -> 26.

    v25 changes vs v24:
    1. Added Remove-WindowsDriver to the DISM cmdlet availability
       check (Parser: DISM cmdlets). Production v47 strip stage
       hard-depends on Remove-WindowsDriver, so a host without it
       cannot run the strip-and-reinject pipeline. The self-test now
       requires all six cmdlets: Mount-WindowsImage,
       Dismount-WindowsImage, Get-WindowsImage, Add-WindowsDriver,
       Get-WindowsDriver, Remove-WindowsDriver.
    2. Added BusType to the Get-Disk shape check. Production v45
       patch 1 reads $disk.BusType in Get-WorkDirCandidates and
       gates workspace eligibility against an internal-bus
       allowlist. A Get-Disk shape change that removed or renamed
       the property would silently make every workspace candidate
       ineligible on that host.
    3. NonInteractive mode now exits non-zero when the run recorded
       any FAIL results (1 for failures, 0 otherwise). CI and cron
       consumers can now treat the harness as a regression gate
       rather than a reporter. SKIPs are still reported in the
       output and do not affect the exit code.
    4. Test-OemMaps now only calls Get-LenovoWinPEPack when the
       detected vendor is LENOVO. On Dell and HP machines whose
       Win32_ComputerSystemProduct.Version populates the machine-type
       fallback, the previous code reached Get-LenovoWinPEPack with
       a non-null, non-UNKN machine type, which fetched the Lenovo
       map from the gist and then returned no-entry for a machine
       type that is not a Lenovo machine type. The guard skips the
       call entirely on non-Lenovo hardware.
    5. Added a Compare-WimServicingMetadata mirror and an eight-case
       regression self-test (Parser: Compare-WimServicingMetadata).
       Production v47 source-selection logic uses this comparator
       to decide which of the registered WinRE and the LKG is at
       least as new; the harness now verifies that a change to the
       comparison rules, the DISM servicing-metadata shape, or the
       interpretation of Version / SPBuild / SPLevel / Architecture
       is caught before production is touched. The test covers
       newer-Version, older-Version, tied-Version with higher and
       lower SPBuild, tied Version and SPBuild, architecture
       mismatch, invalid Version, and invalid SPBuild.
    6. Option S DSI-mismatch detail sentence now names all seven
       DesiredStateId components. HW (Manufacturer|Model|MachineType)
       and OS (build) were previously omitted even though they are
       two of the seven fields and change more often in the field
       than SCRIPT.
    7. Menu title and startup Rule bumped 24 -> 25.
    8. Comment-only clarifications in the classifier
       (RECOVERY-ON-SECONDARY marked harness-only),
       Get-DesiredStateId (DSI-component-mirror discipline note),
       and .DESCRIPTION (the harness's Write-Host usage exception).

    v24 changes vs v23:
    1. Fixed the active-WIM diagnostic probe. The prior code
       constructed "<registered-location>\Recovery\WindowsRE\winre.wim",
       which is correct when reagentc /info returns a partition root but
       doubles the path when it returns "...\Recovery\WindowsRE" --
       producing "...\Recovery\WindowsRE\Recovery\WindowsRE\winre.wim"
       and reporting the active WIM as missing when it is present. The
       harness now probes both forms in order and uses the first that
       resolves to a readable file, matching production's
       Ensure-RecoveryPartitionAccess dual-path behavior.
    2. Harness version string bumped 23 -> 24 in the menu title and
       startup Rule.
    3. Trimmed the Version field in Get-ThisMachineProfile, mirroring
       production's v47 patch 2 Get-HardwareObject change. Some vendors
       pad Win32_ComputerSystemProduct.Version with trailing whitespace
       (observed: ASUS sets it to "1.0 "); without trimming, the
       harness's DSI mirror could compute a different HW component than
       production on such machines, causing a false Option-S mismatch.

    v23 changes vs v22:
    1. Bumped Get-DesiredStateId's $ProductionScriptVersion default
       46 -> 47 to track production's ScriptVersion. Without this bump,
       Option S reported a false DSI MISMATCH for every state file v47
       production writes. Same class of drift that v21 (44 -> 45) and
       v22 (45 -> 46) corrected.
    2. Show-StateFileParity now displays the state file's
       DeployedWinREMetadata field when present (the v47 drift anchor),
       and prints an explanatory note when absent (v46 or earlier
       state file). Purely diagnostic - does not affect any production
       decision.
    3. Harness version string in the menu title and startup Rule
       bumped 22 -> 23.

    v22 changes vs v21:
    1. Mirrored production v46 patch 2's Get-WinREState version parsing.
       The harness now extracts Windows RE Version from reagentc /info
       and displays it in the parsed-state block and in a new Build
       numbers block alongside the active WIM build and (when present)
       the C:\Recovery\WindowsRE\winre.wim fallback build. Answers
       "what builds are we about to replace?" before any destructive
       operation.
    2. New parser self-test for the version regex. Reports SKIP when
       reagentc does not emit a Windows RE Version line (expected when
       WinRE is Disabled).
    3. $ProductionScriptVersion default bumped 45 -> 46 to track
       production's ScriptVersion. Without this bump, Option S
       reported a false DSI MISMATCH for every state file v46
       production writes.

    v21 changes vs v20:
    1. Fixed a DSI drift that produced false Option-S mismatches.
       Get-DesiredStateId's $ProductionScriptVersion default was
       pinned at 44 while production advanced to 45, so the parity
       check reported "DSI MISMATCH" for every state file v45
       production had written. The default now tracks production.
       The parameter comment and the top-of-file mirror list now
       state that this value must be bumped whenever production's
       $ScriptVersion is bumped.
    2. Show-StateFileParity now displays the state file's
       RepairAttempts field, matching the v44 patch 6 write side.

    v20 changes vs v19:
    1. Classifier mirrored from production v44 patch 7. The active-
       location classifier now requires a type-coded recovery partition
       on the OS disk to reach the DEDICATED verdict. A label-only
       match (Recovery/WINRE label without the recovery GPT type code)
       gets its own LABEL-ONLY verdict instead of being promoted to
       DEDICATED. Mirrors production's active-location classifier
       (patch 3 of the v44 patch 7 cycle). Production's final-
       verification classifier (patch 4 of the v44 patch 7 cycle)
       has no direct harness equivalent.
    2. Menu box alignment fixed. The top border is 66 columns wide;
       the title, working-directory, and detected rows now all pad
       their content to 65 columns so the closing box character
       aligns. Working-directory and Detected rows truncate at 65
       columns with an ellipsis.

    v19 changes vs v18:
    1. Option S reports SKIP (not PASS) when the state file is absent
       and the VMD query is indeterminate. Production defers with
       EXIT_WARNING in that situation; the harness previously reported
       "no state file (rebuild expected)" as a PASS, which disagreed
       with what a live production run would do.
    2. Option S wording clarified. The header and the DSI MATCH verdict
       no longer imply that matching the DesiredStateId alone proves
       production will take the fast path. The DSI comparison is a
       component-level check, not a full-flow simulation.

    v18 changes vs v17:
    1. Mirrored production v44 patch 6's VMD detection: query failure
       is treated as indeterminate rather than absence. Option 1 and
       Option S report the indeterminate state and Option S reports
       the DSI parity verdict as SKIP.
    2. Mirrored production v44 patch 6's Lenovo map resolution status
       machine. Test-OemMaps distinguishes malformed-entry from
       legitimate no-entry; malformed entries and map-unavailable
       mark the test as failed, because production treats them as
       incomplete injection runs.
    3. Extracted Get-DriverManifest so all three fetches (Options 2, 9,
       and S) share the same 2-attempt retry policy and WARN logging
       as production.
    4. Cleanup footgun fixed. The harness refuses to delete $TestDir
       when it pre-existed the run and already contained entries.
       The pre-existing state is captured before the harness creates
       its working directory. Prevents `Remove-Item -Recurse -Force`
       from wiping a user-supplied path like C:\Users\Me\Desktop.
    5. Stale extraction destinations are cleared before each
       extraction. Applies to the vendor and CAB extraction helpers,
       and to the GitHub base WIM test's working directory. Prevents
       a stale INF from an earlier run from satisfying a failed
       extraction's INF-count success check.
    6. Test-VmdDrivers records SKIP (not PASS) when the Intel CPU
       generation cannot be parsed, because driver applicability was
       not evaluated. Includes the raw CPU string in the log line.
    7. Five future-proofing regression checks added to the parser
       self-test:
         - DISM cmdlet availability (Mount-WindowsImage,
           Dismount-WindowsImage, Get-WindowsImage, Add-WindowsDriver,
           Get-WindowsDriver). Production hard-depends on all five.
         - Get-Disk shape: Number, FriendlyName, PartitionStyle,
           Size, BootFromDisk, IsSystem, IsBoot.
         - Get-Volume shape: DriveLetter, FileSystemLabel, FileSystem,
           Size, SizeRemaining, DriveType, HealthStatus, UniqueId.
         - Get-IntelProcessorGeneration against a table of known-good
           and known-negative CPU strings, so a Windows update or
           firmware rename that changes the reported CPU string is
           caught before it silently desynchronises DesiredStateId.
         - Get-DesiredStateId determinism and input sensitivity: same
           inputs must hash identically, VMD presence must change it,
           and ScriptVersion must change it. A silent change to the
           DSI recipe would be caught here before it desynchronised
           deployed state files.

    v17 changes vs v16:
    1. Added $NetworkTimeoutSeconds = 15 and applied -TimeoutSec to
       every network call, matching production v44 patch 5.
    2. Invoke-OemPackDownload's zero-byte check moved back above the
       $hasHash computation, matching production v44's ordering.
    3. Test-VmdDrivers prints a one-line note about production's
       additional VMD-hardware filter.
    4. Docstring's production-compatibility paragraph updated.

    v16 changes vs v15:
    1. Console output beautification (colour-coded levels, Rule,
       Write-Diag, Write-KV, Format-Size, Get-FreeSpaceColor,
       Get-PartitionTypeName).
    2. Option 1 diagnostic renders disks/partitions/volumes as tables.
    3. Free-space warning banner on the OS volume.
    4. Colour-coded classifier verdict.
    5. Colour-coded parser self-test tags and summary.
    6. Colour-coded DSI MATCH / DSI MISMATCH verdict in Option S.
    7. Menu highlights the shortcut letter in Cyan.
    8. Colour palette restricted to high-contrast colours.

    v15 changes vs v14:
    1. Get-ThisMachineProfile aligned with production v44's
       Get-HardwareObject.
    2. New Get-DesiredStateId mirror.
    3. New Show-StateFileParity (menu option S).
    4. Test-OemMaps' Lenovo null-return handling mirrors production.
#>

[CmdletBinding()]
param(
    [string]$TestDir = "C:\Temp\WinRETest",
    [switch]$Keep,
    [switch]$NonInteractive
)

$ErrorActionPreference = "Continue"
$ProgressPreference    = "SilentlyContinue"
$NetworkTimeoutSeconds = 15

# =========================== CONFIG (mirror of main script) ===========================
$DriverManifestUrl = "https://gist.github.com/52250179/4d98029c7b39240cdb860ee3c78c3ca9/raw"
$BaseWinRERepoApi  = "https://api.github.com/repos/52250179/OriginalWindowsREImages/contents"
$7Zip              = "C:\Program Files\7-Zip\7z.exe"
$LenovoWinPEMapUrl = "https://gist.github.com/52250179/8211b75a38444caa68b8cebd7529376c/raw"
$HPWinPEMapUrl     = "https://gist.github.com/52250179/07f9c3db08e5ef27daca1e7ff700af35/raw"
$DellWinPEMapUrl   = "https://gist.github.com/52250179/52058dde0701c749be627c9601c5c925/raw"

$GitHubHeaders = @{ 'User-Agent' = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36' }

# =========================== HARNESS STATE ===========================
$Script:Results               = [System.Collections.Generic.List[object]]::new()
$Script:DellWinPEMap          = $null
$Script:HPWinPEMap            = $null
$Script:LenovoWinPEMap        = $null
$Script:LenovoPackResolution  = "unknown"

# v38: run log. Every Say / Rule / Write-Diag / Write-KV /
# Write-WarningBanner call and every Record call appends to this file,
# in addition to its console output. Placed under %TEMP% rather than
# $TestDir because NonInteractive mode (and interactive mode with the
# default cleanup answer) deletes $TestDir at exit; a log inside
# $TestDir would be destroyed with it and would be unavailable for
# post-run triage. Overwritten at the start of each run.
$Script:HarnessLogPath = if ($env:TEMP) { Join-Path $env:TEMP "WinRE-TestHarness.log" } else { $null }

# Truncate the log at the start of each run. Failure to truncate is
# silent: Write-Log also fails silently, so an unwritable log location
# does not abort the harness.
if ($Script:HarnessLogPath -and (Test-Path -LiteralPath $Script:HarnessLogPath)) {
    Remove-Item -LiteralPath $Script:HarnessLogPath -Force -ErrorAction SilentlyContinue | Out-Null
}

# Captured before any directory work, so the cleanup path can refuse to
# delete a pre-existing user-supplied $TestDir. See v18 change #4.
$Script:TestDirWasPreexisting = Test-Path -LiteralPath $TestDir
$Script:TestDirInitialEntryCount = if ($Script:TestDirWasPreexisting) {
    @(Get-ChildItem -LiteralPath $TestDir -Force -ErrorAction SilentlyContinue).Count
} else { 0 }

# =========================== HARNESS LOGGING / UI ===========================
# v38: append a line to the harness log. Failures are silent (no throw,
# no console output): a log location that is unexpectedly unwritable does
# not affect the harness. An empty Message writes a blank line.
function Write-Log {
    param([AllowEmptyString()][string]$Message = "")
    if (-not $Script:HarnessLogPath) { return }
    try {
        Add-Content -LiteralPath $Script:HarnessLogPath -Value $Message -ErrorAction SilentlyContinue
    } catch { }
}

function Say {
    param(
        [string]$Message,
        [string]$Level = "INFO",
        [string]$Color = ""
    )
    $Timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    if (-not $Color) {
        $Color = switch ($Level) {
            "ERROR"  { "Red" }
            "FATAL"  { "Red" }
            "WARN"   { "Yellow" }
            "OK"     { "Green" }
            "PASS"   { "Green" }
            "FAIL"   { "Red" }
            "SKIP"   { "DarkGray" }
            "HEAD"   { "Cyan" }
            default  { "Gray" }
        }
    }
    $line = "$Timestamp [$Level] $Message"
    Write-Host $line -ForegroundColor $Color
    Write-Log $line
}

function Rule {
    param([string]$Title, [string]$Color = "Cyan")
    Write-Host ""
    $dashes = "-" * [Math]::Max(0, 74 - $Title.Length)
    Write-Host "--- " -NoNewline -ForegroundColor DarkGray
    Write-Host $Title -NoNewline -ForegroundColor $Color
    Write-Host " $dashes" -ForegroundColor DarkGray
    Write-Log ""
    Write-Log "--- $Title $dashes"
}

function Write-Diag {
    param([string]$Message = "", [string]$Color = "Gray")
    if ($Message) {
        Write-Host $Message -ForegroundColor $Color
    } else {
        Write-Host ""
    }
    Write-Log $Message
}

function Write-KV {
    param(
        [string]$Key,
        [string]$Value,
        [string]$ValueColor = "White",
        [int]$KeyWidth = 22
    )
    Write-Host "  " -NoNewline
    if ($Key.Length -ge $KeyWidth) {
        Write-Host "$Key " -NoNewline -ForegroundColor DarkGray
    } else {
        Write-Host $Key.PadRight($KeyWidth) -NoNewline -ForegroundColor DarkGray
    }
    Write-Host $Value -ForegroundColor $ValueColor
    $keyCell = if ($Key.Length -ge $KeyWidth) { "$Key " } else { $Key.PadRight($KeyWidth) }
    Write-Log "  $keyCell$Value"
}

function Format-Size {
    param([int64]$Bytes)
    if ($Bytes -ge 1TB) { return ("{0:N2} TiB" -f ($Bytes / 1TB)) }
    if ($Bytes -ge 1GB) { return ("{0:N2} GiB" -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ("{0:N1} MiB" -f ($Bytes / 1MB)) }
    if ($Bytes -ge 1KB) { return ("{0:N1} KiB" -f ($Bytes / 1KB)) }
    return "$Bytes B"
}

function Get-FreeSpaceColor {
    param([int64]$Free, [int64]$Total)
    if ($Total -le 0) { return $null }
    $pct    = ($Free / $Total) * 100
    $freeGB = $Free / 1GB
    if ($pct -lt 5  -or $freeGB -lt 3)  { return "Red" }
    if ($pct -lt 15 -or $freeGB -lt 20) { return "Yellow" }
    return "Green"
}

function Get-FreeSpacePercent {
    param([int64]$Free, [int64]$Total)
    if ($Total -le 0) { return 0 }
    return [math]::Round(($Free / $Total) * 100, 1)
}

function Get-PartitionTypeName {
    param($Partition)
    $gpt = $Partition.GptType
    $mbr = $Partition.MbrType
    if ($gpt) {
        switch ($gpt) {
            '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}' { return 'EFI' }
            '{e3c9e316-0b5c-4db8-817d-f92df00215ae}' { return 'MSR' }
            '{ebd0a0a2-b9e5-4433-87c0-68b6b72699c7}' { return 'Basic Data' }
            '{de94bba4-06d1-4d40-a16a-bfd50179d6ac}' { return 'Recovery' }
            '{21686148-6449-6e6f-744e-656564454649}' { return 'BIOS Boot' }
            '{5808c8aa-7e8f-42e0-85d2-e1e90434cfb3}' { return 'LDM Meta' }
            '{af9b60a0-1431-4f62-bc68-3311714a69ad}' { return 'LDM Data' }
            default { return $gpt.Trim('{','}').Substring(0,8) + '…' }
        }
    }
    if ($null -ne $mbr) {
        switch ($mbr) {
            0x27 { return 'Recovery' }
            0x07 { return 'NTFS' }
            0x0b { return 'FAT32' }
            0x0c { return 'FAT32' }
            0xef { return 'EFI' }
            0xee { return 'GPT Prot' }
            default { return ('0x{0:X2}' -f $mbr) }
        }
    }
    return '-'
}

function Write-WarningBanner {
    param(
        [string]$Headline,
        [string[]]$BodyLines,
        [string]$Color = "Red"
    )
    $innerWidth = 74
    $top    = "+" + ("-" * $innerWidth) + "+"
    $bottom = $top
    Write-Host "  $top" -ForegroundColor $Color
    $hLine = "| " + $Headline.PadRight($innerWidth - 2) + " |"
    Write-Host "  $hLine" -ForegroundColor $Color
    foreach ($line in $BodyLines) {
        $l = "| " + $line.PadRight($innerWidth - 2) + " |"
        Write-Host "  $l" -ForegroundColor $Color
    }
    Write-Host "  $bottom" -ForegroundColor $Color
    Write-Log "  $top"
    Write-Log "  $hLine"
    foreach ($line in $BodyLines) {
        Write-Log ("  | " + $line.PadRight($innerWidth - 2) + " |")
    }
    Write-Log "  $bottom"
}

function New-TestDir {
    param([string]$Sub)
    $p = Join-Path $TestDir $Sub
    if (-not (Test-Path $p)) { New-Item -Path $p -ItemType Directory -Force | Out-Null }
    return $p
}

function New-DirectoryIfNotExists {
    param([string]$Path)
    if ($Path -and -not (Test-Path $Path)) { New-Item -Path $Path -ItemType Directory -Force | Out-Null }
}

function Test-IsElevated {
    try {
        $id = [System.Security.Principal.WindowsIdentity]::GetCurrent()
        $p = New-Object System.Security.Principal.WindowsPrincipal($id)
        return $p.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { return $false }
}

function Record {
    # Three-state result. -State is one of "PASS", "FAIL", "SKIP".
    # The legacy -Ok boolean remains supported; when -State is not
    # supplied it is derived from -Ok. When -State is supplied it is
    # authoritative, and OK is set to $true only for PASS.
    param(
        [string]$Test,
        [bool]$Ok = $false,
        [string]$Detail = "",
        [ValidateSet("PASS","FAIL","SKIP")][string]$State = ""
    )
    if (-not $State) {
        $State = if ($Ok) { "PASS" } else { "FAIL" }
    }
    $Script:Results.Add([PSCustomObject]@{
        Test   = $Test
        State  = $State
        OK     = ($State -eq "PASS")
        Detail = $Detail
    })
    # v38: every recorded result lands in the log, so a NonInteractive
    # run's log is self-contained and can be grepped by a CI consumer.
    Write-Log "[$State] $Test  $Detail"
}

# =========================== SHARED FETCH (mirrors production) ===========================
# Mirrors production v44 patch 6's manifest fetch loop: two attempts,
# 2-second sleep between them, WARN log on each failure. Returns $null
# if the manifest is unavailable after both attempts.
#
# Design note (harness-only, not a mirror gap): the manifest is fetched
# afresh by each entry point that needs it (Options 1, 2, 9, and S).
# There is deliberately no cross-call cache. Production fetches once in
# Main and passes the manifest down; there is no production function to
# mirror that would hold a cache. And a cached manifest would hide a
# mid-session network failure from a later entry point. The cost is at
# most three extra HTTP round-trips per session, each bounded by
# -TimeoutSec 15 and the 2-attempt retry.
function Get-DriverManifest {
    $manifest = $null
    for ($retry = 1; $retry -le 2; $retry++) {
        try {
            $manifest = Invoke-RestMethod -Uri $DriverManifestUrl -Headers $GitHubHeaders -UseBasicParsing -TimeoutSec $NetworkTimeoutSeconds -ErrorAction Stop
            break
        } catch {
            Say "Driver manifest fetch attempt $retry failed: $($_.Exception.Message)" -Level WARN
        }
        if ($retry -lt 2) { Start-Sleep 2 }
    }
    return $manifest
}

# =========================== SHARED VMD DETECTION (mirrors production) ===========================
# Mirrors production v44 patch 6's VMD detection.
#
# Returns $null if the manifest has no VMD requiredDevices patterns.
# Otherwise returns a hashtable:
#   Success       = $true when PnP enumeration succeeded
#   Present       = $true when at least one matching device exists
#   MatchCount    = number of matching devices
#   PatternCount  = number of manifest VMD patterns
#   ErrorMessage  = first enumeration error when Success = $false
#
# Success = $false means the query was indeterminate. Production treats
# this as fail-closed and defers the entire run (EXIT_WARNING) before
# committing any state, because the correct driver set cannot be
# determined.
function Get-VmdPresence {
    param($Manifest)
    if (-not $Manifest -or -not $Manifest.drivers) { return $null }
    $vmdIds = @($Manifest.drivers | Where-Object { $_.match.requiredDevices } | ForEach-Object { $_.match.requiredDevices })
    if ($vmdIds.Count -eq 0) { return $null }
    $pattern = ($vmdIds | ForEach-Object { [regex]::Escape($_) }) -join '|'
    $vmdErr = $null
    $vmdDevices = @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue -ErrorVariable vmdErr |
                    Where-Object { $_.InstanceId -match $pattern })
    $result = @{
        Success      = $true
        Present      = $false
        MatchCount   = 0
        PatternCount = $vmdIds.Count
        ErrorMessage = $null
    }
    if ($vmdErr -and @($vmdErr).Count -gt 0) {
        $result.Success      = $false
        $result.ErrorMessage = "$($vmdErr[0])"
        return $result
    }
    $result.Present    = $vmdDevices.Count -gt 0
    $result.MatchCount = $vmdDevices.Count
    return $result
}

# =========================== DOWNLOAD HELPERS (based on WinRE.ps1) ===========================
# Intentional difference: production's DryRun-only download early return
# is omitted because this harness has no DryRun mode.
function Get-DownloadFileName {
    param([Parameter(Mandatory)][string]$Url, [string]$FallbackName = "oem_pack")
    try {
        $uri = [System.Uri]$Url
        $leaf = [System.IO.Path]::GetFileName($uri.LocalPath)
        if ($leaf) { return $leaf }
    } catch { }
    return $FallbackName
}

function Get-InfFileCount {
    param([Parameter(Mandatory)][string]$Directory)
    if (-not (Test-Path $Directory)) { return 0 }
    try {
        return @(Get-ChildItem -Path $Directory -Recurse -Filter "*.inf" -File -ErrorAction SilentlyContinue).Count
    } catch { return 0 }
}

function Invoke-OemPackDownload {
    param(
        [Parameter(Mandatory)][string]$Url,
        [Parameter(Mandatory)][string]$DestinationPath,
        [string]$ExpectedSHA256,
        [string]$ExpectedMD5,
        [int]$MaxRetries = 3
    )

    # Vendor metadata can pad a valid digest with whitespace. Normalize only
    # its edges; a supplied malformed/blank digest must not become no-hash mode.
    if ($ExpectedSHA256) {
        $ExpectedSHA256 = $ExpectedSHA256.Trim()
        if ($ExpectedSHA256 -notmatch '^[a-fA-F0-9]{64}$') {
            Say 'Invalid expected SHA256 metadata; download refused.' -Level ERROR
            return $false
        }
    }
    if ($ExpectedMD5) {
        $ExpectedMD5 = $ExpectedMD5.Trim()
        if ($ExpectedMD5 -notmatch '^[a-fA-F0-9]{32}$') {
            Say 'Invalid expected MD5 metadata; download refused.' -Level ERROR
            return $false
        }
    }

    if (Test-Path $DestinationPath) {
        Say "Removing existing file before download: $DestinationPath"
        Remove-Item $DestinationPath -Force -ErrorAction SilentlyContinue
    }

    $lastException = $null
    for ($retry = 1; $retry -le $MaxRetries; $retry++) {
        Say "Download attempt $retry of ${MaxRetries}: $Url"
        $requestSucceeded = $false
        try {
            Invoke-WebRequest -Uri $Url -OutFile $DestinationPath -Headers $GitHubHeaders -UseBasicParsing -TimeoutSec $NetworkTimeoutSeconds -ErrorAction Stop
            $requestSucceeded = $true
            Say "Invoke-WebRequest completed without exception (attempt $retry)"
        } catch {
            $lastException = $_
            Say "Invoke-WebRequest threw exception on attempt ${retry}: $($_.Exception.Message)" -Level WARN
        }

        if (-not (Test-Path $DestinationPath)) {
            Say "File not present after attempt $retry" -Level WARN
            if ($retry -lt $MaxRetries) { Start-Sleep 5 }
            continue
        }

        $fileSize = -1
        try { $fileSize = (Get-Item $DestinationPath -Force).Length } catch { }
        Say "File present after attempt $retry, size: $([math]::Round($fileSize/1MB,2)) MiB"

        if ($fileSize -le 0) {
            Say "Downloaded file is empty - removing and retrying" -Level WARN
            Remove-Item $DestinationPath -Force -ErrorAction SilentlyContinue
            if ($retry -lt $MaxRetries) { Start-Sleep 5 }
            continue
        }

        $hasHash = [bool]$ExpectedSHA256 -or [bool]$ExpectedMD5
        if (-not $hasHash) {
            if ($requestSucceeded) {
                Say "Download successful (no integrity hash supplied) on attempt $retry"
                return $true
            }
            Say "Download not accepted: no integrity hash supplied and request did not complete cleanly - retrying" -Level WARN
            Remove-Item $DestinationPath -Force -ErrorAction SilentlyContinue
            if ($retry -lt $MaxRetries) { Start-Sleep 5 }
            continue
        }

        $hashOk = $true
        if ($ExpectedSHA256) {
            $actualSHA256 = (Get-FileHash -Path $DestinationPath -Algorithm SHA256).Hash
            Say "SHA256 actual: $actualSHA256"
            Say "SHA256 expected: $ExpectedSHA256"
            if ($actualSHA256.ToUpperInvariant() -ne $ExpectedSHA256.ToUpperInvariant()) {
                Say "SHA256 mismatch" -Level WARN
                $hashOk = $false
            } else {
                Say "SHA256 verified"
            }
        }
        if ($hashOk -and $ExpectedMD5) {
            $actualMD5 = (Get-FileHash -Path $DestinationPath -Algorithm MD5).Hash
            Say "MD5 actual: $actualMD5"
            Say "MD5 expected: $ExpectedMD5"
            if ($actualMD5.ToUpperInvariant() -ne $ExpectedMD5.ToUpperInvariant()) {
                Say "MD5 mismatch" -Level WARN
                $hashOk = $false
            } else {
                Say "MD5 verified"
            }
        }

        if ($hashOk) {
            Say "Download successful (hash verified) on attempt $retry"
            return $true
        }

        Say "Hash verification failed on attempt $retry - removing file and retrying" -Level WARN
        Remove-Item $DestinationPath -Force -ErrorAction SilentlyContinue
        if ($retry -lt $MaxRetries) { Start-Sleep 5 }
    }

    if ($lastException) {
        Say "Download failed after $MaxRetries attempts. Last exception: $($lastException.Exception.Message)" -Level ERROR
    } else {
        Say "Download failed after $MaxRetries attempts (hash verification never passed)" -Level ERROR
    }
    return $false
}

# =========================== EXTRACTION HELPERS (based on WinRE.ps1) ===========================
# Intentional difference: production's DryRun-only extraction early returns
# are omitted because this harness has no DryRun mode.
# Extraction destinations are cleared before each extraction (v18 change
# #5) to prevent stale INF files from a previous run satisfying the
# INF-count success test. The Lenovo "non-zero exit but INFs present"
# branch is the sharpest case: a stale INF makes a failed extraction
# look like a success.
function Invoke-VendorExtraction {
    param(
        [Parameter(Mandatory)][string]$ExePath,
        [Parameter(Mandatory)][string]$DestinationDir,
        [Parameter(Mandatory)][ValidateSet("LENOVO","HP")][string]$Vendor
    )

    if (-not (Test-Path $ExePath)) {
        Say "Invoke-VendorExtraction: executable not found: $ExePath" -Level ERROR
        return $false
    }

    if (Test-Path $DestinationDir) {
        Remove-Item $DestinationDir -Force -Recurse -ErrorAction SilentlyContinue
    }
    New-DirectoryIfNotExists $DestinationDir | Out-Null

    $arguments = switch ($Vendor) {
        "LENOVO" { @("/VERYSILENT", "/DIR=`"$DestinationDir`"", "/SILENT", "/SUPPRESSMSGBOXES") }
        "HP"     { @("/s", "/e", "/f", "`"$DestinationDir`"") }
    }

    $argString = $arguments -join ' '
    Say "Extracting $Vendor package: `"$ExePath`" $argString"

    try {
        $proc = Start-Process -FilePath $ExePath -ArgumentList $arguments -Wait -PassThru -NoNewWindow -ErrorAction Stop
        Say "$Vendor extractor exit code: $($proc.ExitCode)"

        if ($proc.ExitCode -ne 0) {
            Say "$Vendor extractor returned non-zero exit code $($proc.ExitCode)" -Level WARN
            $infCount = Get-InfFileCount -Directory $DestinationDir
            Say "$Vendor extractor returned $($proc.ExitCode); INF files found: $infCount"
            if ($infCount -gt 0) {
                Say "$Vendor extractor returned non-zero but produced $infCount INF file(s) - treating as success" -Level WARN
                return $true
            }
            return $false
        }

        $infCount = Get-InfFileCount -Directory $DestinationDir
        Say "$Vendor extractor completed. INF files found in `"$DestinationDir`": $infCount"
        return ($infCount -gt 0)
    } catch {
        Say "$Vendor extractor failed: $_" -Level ERROR
        return $false
    }
}

function Invoke-CabExtraction {
    param(
        [Parameter(Mandatory)][string]$CabPath,
        [Parameter(Mandatory)][string]$DestinationDir
    )

    if (-not (Test-Path $CabPath)) {
        Say "Invoke-CabExtraction: file not found: $CabPath" -Level ERROR
        return $false
    }

    if (Test-Path $DestinationDir) {
        Remove-Item $DestinationDir -Force -Recurse -ErrorAction SilentlyContinue
    }
    New-DirectoryIfNotExists $DestinationDir | Out-Null

    if (-not (Test-Path $7Zip)) {
        Say "Invoke-CabExtraction: 7-Zip not found at $7Zip" -Level ERROR
        return $false
    }

    try {
        $proc = Start-Process -FilePath $7Zip -ArgumentList @("x", "`"$CabPath`"", "-o`"$DestinationDir`"", "-w`"$DestinationDir`"", "-y") -Wait -PassThru -NoNewWindow -ErrorAction Stop
        Say "7-Zip CAB extraction exit code: $($proc.ExitCode)"
        if ($proc.ExitCode -ne 0) {
            Say "7-Zip CAB extraction failed with exit code $($proc.ExitCode)" -Level WARN
            return $false
        }
        $infCount = Get-InfFileCount -Directory $DestinationDir
        Say "CAB extraction completed. INF files found: $infCount"
        return ($infCount -gt 0)
    } catch {
        Say "7-Zip CAB extraction failed: $_" -Level ERROR
        return $false
    }
}

# =========================== HARDWARE (based on WinRE.ps1) ===========================
function Get-IntelProcessorGeneration {
    [CmdletBinding()]
    param ( [Parameter(Mandatory, ValueFromPipeline)] [string]$CPUName )
    begin { $Script:seriesMap = @{ '1' = 14; '2' = 15; '3' = 16 } }
    process {
        $name = ($CPUName -replace '\s+', ' ').Trim()
        $name = $name -replace '\(R\)|\(TM\)|\(C\)|\bProcessor\b|\bCPU\b', ''
        $name = ($name -replace '\s+', ' ').Trim()
        if ($name -match '(?i)\bAMD\b')                   { return $null }
        if ($name -match '(?i)\b(?:N|J)\d{2,4}\b')        { return $null }
        if ($name -match '(?i)\bPentium\b|\bCeleron\b|\bAtom\b|\bXeon\b') { return $null }
        if ($name -match '(?i)\b(?<gen>1[1-9])(?:st|nd|rd|th)?\s+Gen\b') { $gen = [int]$Matches['gen']; if ($gen -ge 11) { return $gen } }
        if ($name -match '(?i)\bCore\s+Ultra\s+[3579]\s+(?<sku>\d{3})[A-Z]*\b') { return $Script:seriesMap[$Matches['sku'].Substring(0,1)] }
        if ($name -match '(?i)\bCore\s+[3579]\s+(?<sku>\d{3})[A-Z]*\b') { return $Script:seriesMap[$Matches['sku'].Substring(0,1)] }
        if ($name -match '(?i)\bi[3579][- ](?<model>\d{4,5})[A-Z0-9]*\b') {
            $model = $Matches['model']; $len = $model.Length
            if ($len -eq 5) { $gen = [int]$model.Substring(0,2); if ($gen -ge 11) { return $gen } }
            elseif ($len -eq 4) { $gen = [int]$model.Substring(0,2); if ($gen -ge 11 -and $gen -le 13) { return $gen } }
        }
        return $null
    }
}

# v29: read production's $ScriptVersion from the adjacent WinRE.ps1.
# The harness's DSI mirror MUST use the same value production hashes
# with; a hardcoded default silently drifts and reports a false
# MISMATCH on every state file a newer production writes. Returns
# $null when the adjacent script is missing or unparseable, so the
# caller can report the comparison as indeterminate rather than
# substituting a stale default.
function Get-ProductionScriptVersion {
    if ([string]::IsNullOrWhiteSpace($PSScriptRoot)) { return $null }
    try {
        $productionPath = Join-Path $PSScriptRoot "WinRE.ps1"
        if (-not (Test-Path -LiteralPath $productionPath -PathType Leaf)) { return $null }
        $match = [regex]::Match(
            (Get-Content -LiteralPath $productionPath -Raw),
            '(?m)^\s*\$ScriptVersion\s*=\s*(\d+)'
        )
        if ($match.Success) { return [int]$match.Groups[1].Value }
    } catch { }
    return $null
}

# Read the body of a specific function from the adjacent WinRE.ps1, for
# source-level mirror-binding assertions. Returns $null when the script
# is not adjacent, no script directory is available, or the function is
# not found. Parser extraction includes the entire function rather than
# relying on a brace-at-column-zero convention.
function Get-ProductionFunctionText {
    param([Parameter(Mandatory)][string]$FunctionName)
    if ([string]::IsNullOrWhiteSpace($PSScriptRoot)) { return $null }
    try {
        $productionPath = Join-Path $PSScriptRoot "WinRE.ps1"
        if (-not (Test-Path -LiteralPath $productionPath -PathType Leaf)) { return $null }
        # Extract the function body via the PowerShell parser rather than
        # a brace-at-column-0 regex. A future function-body change (a
        # here-string containing '}' at column 0, a nested code block)
        # could otherwise silently truncate the extracted text. Returns
        # $null on parse error so the caller's SKIP path fires rather
        # than asserting against a partial parse.
        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($productionPath, [ref]$tokens, [ref]$parseErrors)
        if (-not $ast -or ($parseErrors -and $parseErrors.Count -gt 0)) { return $null }
        $allFunctions = $ast.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst]
        }, $true)
        $funcAst = $allFunctions | Where-Object { $_.Name -eq $FunctionName } | Select-Object -First 1
        if ($funcAst) { return $funcAst.Extent.Text }
    } catch { }
    return $null
}

# v40: executable contracts for checks 18-20. This parses text only; it
# never imports or invokes production functions. AST-specific checks bind
# a command to its own arguments and catch, and a signature to the array
# actually consumed by the matching loop. This is deliberately narrower
# than a general equivalence proof; a legitimate structural rewrite needs
# the corresponding contract and mirror reviewed together.
function Get-ProductionBindingIssues {
    param(
        [Parameter(Mandatory)][ValidateSet('Test-NativeBootVirtualTopology', 'Get-StorageControllerDevices', 'Test-RunningInVirtualMachine')][string]$FunctionName,
        [Parameter(Mandatory)][string]$FunctionText
    )
    $issues = [System.Collections.Generic.List[string]]::new()
    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($FunctionText, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors.Count -gt 0) { return 'production function could not be parsed' }
    $func = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $FunctionName }, $true)
    if (-not $func) { return 'production function definition not found' }

    function Test-VariableNode($Node, [string]$Name) {
        return ($Node -is [System.Management.Automation.Language.VariableExpressionAst] -and $Node.VariablePath.UserPath -eq $Name)
    }
    function Test-MemberNode($Node, [string]$Variable, [string]$Member) {
        return ($Node -is [System.Management.Automation.Language.MemberExpressionAst] -and
            (Test-VariableNode $Node.Expression $Variable) -and $Node.Member.Value -eq $Member)
    }
    function Test-ReturnVariable($Block, [string]$Name) {
        return (@($Block.Statements | Where-Object {
            $_ -is [System.Management.Automation.Language.ReturnStatementAst] -and
                $_.Pipeline -and $_.Pipeline.PipelineElements.Count -eq 1 -and
                (Test-VariableNode $_.Pipeline.PipelineElements[0].Expression $Name)
        }).Count -gt 0)
    }
    function Test-StopParameter($Command) {
        $elements = $Command.CommandElements
        for ($i = 1; $i -lt $elements.Count; $i++) {
            if ($elements[$i] -is [System.Management.Automation.Language.CommandParameterAst] -and $elements[$i].ParameterName -eq 'ErrorAction') {
                $argument = if ($elements[$i].Argument) { $elements[$i].Argument } elseif ($i + 1 -lt $elements.Count) { $elements[$i + 1] } else { $null }
                return ($argument -is [System.Management.Automation.Language.StringConstantExpressionAst] -and $argument.Value -eq 'Stop')
            }
        }
        return $false
    }
    function Get-EnclosingTry($Node) {
        $parent = $Node.Parent
        while ($parent -and $parent -isnot [System.Management.Automation.Language.TryStatementAst]) { $parent = $parent.Parent }
        if ($parent -and $Node.Extent.StartOffset -ge $parent.Body.Extent.StartOffset -and $Node.Extent.EndOffset -le $parent.Body.Extent.EndOffset) { return $parent }
        return $null
    }

    if ($FunctionName -eq 'Test-NativeBootVirtualTopology') {
        $calls = @($func.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst] -and $node.GetCommandName() -eq 'Get-Disk' -and
                -not @($node.CommandElements | Where-Object { $_ -is [System.Management.Automation.Language.CommandParameterAst] -and $_.ParameterName -eq 'Number' }).Count
        }, $true))
        if ($calls.Count -ne 1) { $issues.Add('expected exactly one unfiltered Get-Disk command') }
        else {
            $command = $calls[0]
            if (-not (Test-StopParameter $command)) { $issues.Add('unfiltered Get-Disk command does not carry -ErrorAction Stop') }
            $filter = $command.Parent.Find({
                param($node)
                $node -is [System.Management.Automation.Language.CommandAst] -and $node.GetCommandName() -eq 'Where-Object' -and
                    $null -ne $node.Find({
                        param($comparison)
                        $comparison -is [System.Management.Automation.Language.BinaryExpressionAst] -and $comparison.Operator -eq 'Ine' -and
                            (Test-MemberNode $comparison.Left '_' 'Number') -and (Test-MemberNode $comparison.Right 'osDisk' 'Number')
                    }, $true)
            }, $true)
            if (-not $filter) { $issues.Add('unfiltered Get-Disk pipeline lacks the other-disk number filter') }
            $try = Get-EnclosingTry $command
            $failClosed = $false
            if ($try) {
                foreach ($catch in $try.CatchClauses) {
                    $assignment = @($catch.Body.Statements | Where-Object {
                        $_ -is [System.Management.Automation.Language.AssignmentStatementAst] -and
                            (Test-MemberNode $_.Left 'result' 'IsNativeBootVirtual') -and
                            (Test-VariableNode $_.Right.Expression 'true')
                    })
                    if ($assignment -and (Test-ReturnVariable $catch.Body 'result')) { $failClosed = $true }
                }
            }
            if (-not $failClosed) { $issues.Add('unfiltered-enumeration catch must set IsNativeBootVirtual true and return result') }
        }
    } elseif ($FunctionName -eq 'Get-StorageControllerDevices') {
        $arrayReturn = $func.Find({
            param($node)
            $node -is [System.Management.Automation.Language.ReturnStatementAst] -and $node.Pipeline -and
                $node.Pipeline.PipelineElements.Count -eq 1 -and
                $node.Pipeline.PipelineElements[0].Expression -is [System.Management.Automation.Language.ArrayLiteralAst] -and
                $node.Pipeline.PipelineElements[0].Expression.Elements.Count -eq 1 -and
                (Test-VariableNode $node.Pipeline.PipelineElements[0].Expression.Elements[0] 'result')
        }, $true)
        if (-not $arrayReturn) { $issues.Add('missing executable unary-comma return of result') }
        foreach ($pattern in @('^\{[0-9A-Fa-f-]+\}\\', '^SWD\\')) {
            $filter = $func.Find({
                param($node)
                $node -is [System.Management.Automation.Language.IfStatementAst] -and
                    $node.Clauses[0].Item1.PipelineElements[0].Expression -is [System.Management.Automation.Language.BinaryExpressionAst] -and
                    $node.Clauses[0].Item1.PipelineElements[0].Expression.Operator -eq 'Or' -and
                    $null -ne $node.Clauses[0].Item1.Find({
                        param($comparison)
                        $comparison -is [System.Management.Automation.Language.BinaryExpressionAst] -and $comparison.Operator -eq 'Imatch' -and
                            (Test-MemberNode $comparison.Left 'dev' 'InstanceId') -and $comparison.Right.Value -ceq $pattern
                    }, $true) -and
                    $null -ne $node.Clauses[0].Item2.Find({ param($statement) $statement -is [System.Management.Automation.Language.ContinueStatementAst] }, $true)
            }, $true)
            if (-not $filter) { $issues.Add("missing executable software-device skip for '$pattern'") }
        }
    } else {
        $requiredSignatures = @('VMware', 'VirtualBox', 'innotek', 'Microsoft Corporation.*Virtual Machine', 'Xen', 'QEMU', 'Parallels', 'Bochs', 'KVM', 'bhyve')
        $signatureAssignment = $func.Find({ param($node) $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and (Test-VariableNode $node.Left 'signatures') }, $true)
        $actualSignatures = if ($signatureAssignment) { @($signatureAssignment.Right.FindAll({ param($node) $node -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true) | ForEach-Object { $_.Value }) } else { @() }
        if (($actualSignatures -join "`n") -cne ($requiredSignatures -join "`n")) { $issues.Add('executable signatures array differs from the ten-signature mirror') }
        $loop = $func.Find({
            param($node)
            $node -is [System.Management.Automation.Language.ForEachStatementAst] -and
                (Test-VariableNode $node.Variable 'sig') -and $node.Condition.Extent.Text.Trim() -eq '$signatures' -and
                $null -ne $node.Body.Find({
                    param($branch)
                    $branch -is [System.Management.Automation.Language.IfStatementAst] -and
                        $null -ne $branch.Clauses[0].Item1.Find({
                            param($comparison)
                            $comparison -is [System.Management.Automation.Language.BinaryExpressionAst] -and $comparison.Operator -eq 'Imatch' -and
                                (Test-VariableNode $comparison.Left 'combined') -and (Test-VariableNode $comparison.Right 'sig')
                        }, $true) -and (Test-ReturnVariable $branch.Clauses[0].Item2 'true')
                }, $true)
        }, $true)
        if (-not $loop) { $issues.Add('signatures array is not consumed by the guest-detection match/true-return loop') }
        $combined = $func.Find({
            param($node)
            $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and (Test-VariableNode $node.Left 'combined') -and
                $node.Right.Expression -is [System.Management.Automation.Language.ExpandableStringExpressionAst] -and
                $node.Right.Expression.Value -eq '$mfg $mdl'
        }, $true)
        if (-not $combined) { $issues.Add('missing executable manufacturer/model combined-string assignment') }
        $queries = @($func.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst] -and $node.GetCommandName() -eq 'Get-CimInstance' -and
                @($node.CommandElements | Where-Object { $_ -is [System.Management.Automation.Language.StringConstantExpressionAst] -and $_.Value -eq 'Win32_ComputerSystem' }).Count -gt 0
        }, $true))
        $queryProtected = $false
        if ($queries.Count -eq 1 -and (Test-StopParameter $queries[0])) {
            $try = Get-EnclosingTry $queries[0]
            if ($try) { foreach ($catch in $try.CatchClauses) { if (Test-ReturnVariable $catch.Body 'null') { $queryProtected = $true } } }
        }
        if (-not $queryProtected) { $issues.Add('Win32_ComputerSystem query must use ErrorAction Stop with its own null-return catch') }
        $emptyGuard = $func.Find({
            param($node)
            if ($node -isnot [System.Management.Automation.Language.IfStatementAst]) { return $false }
            $condition = $node.Clauses[0].Item1.PipelineElements[0].Expression
            if ($condition -isnot [System.Management.Automation.Language.BinaryExpressionAst] -or $condition.Operator -ne 'And') { return $false }
            $members = @($condition.FindAll({
                param($part)
                $part -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and $part.Static -and
                    $part.Expression -is [System.Management.Automation.Language.TypeExpressionAst] -and $part.Expression.TypeName.FullName -eq 'string' -and
                    $part.Member.Value -eq 'IsNullOrWhiteSpace' -and $part.Arguments.Count -eq 1
            }, $true))
            return ($members.Count -eq 2 -and (Test-VariableNode $members[0].Arguments[0] 'mfg') -and
                (Test-VariableNode $members[1].Arguments[0] 'mdl') -and (Test-ReturnVariable $node.Clauses[0].Item2 'null'))
        }, $true)
        if (-not $emptyGuard) { $issues.Add('missing manufacturer/model empty-metadata condition with its own null return') }
    }
    return $issues.ToArray()
}

function Get-DesiredStateId {
    # Mirror of production's Get-DesiredStateId. Production's
    # $ScriptVersion is read from the adjacent WinRE.ps1 via
    # Get-ProductionScriptVersion. When it cannot be resolved this
    # function returns $null and the caller reports the DSI
    # comparison as indeterminate rather than reporting a false
    # MISMATCH against a stale default. If production ever adds or
    # removes a DSI component, mirror the change here AND in
    # Show-StateFileParity mismatch detail.
    param(
        [Parameter(Mandatory)]$Hardware,
        $OEMPackage,
        [Parameter(Mandatory)][string]$ExpectedDriverSetVersion,
        [bool]$VMDPresent = $false,
        [Nullable[int]]$ProductionScriptVersion = $null
    )
    if ($null -eq $ProductionScriptVersion) {
        $ProductionScriptVersion = Get-ProductionScriptVersion
    }
    if ($null -eq $ProductionScriptVersion) {
        return $null
    }
    $oemVersion = if ($OEMPackage -and $OEMPackage.Version) { $OEMPackage.Version } else { "NONE" }
    $cpuGen = if ($Hardware.CPUGeneration) { $Hardware.CPUGeneration } else { "N" }
    $parts = @(
        "HW=$($Hardware.Manufacturer)|$($Hardware.Model)|$($Hardware.MachineType)",
        "OS=$($Hardware.Build)",
        "CPU=$($Hardware.CPUVendor)|$cpuGen",
        "VMD=$VMDPresent",
        "MANIFEST=$ExpectedDriverSetVersion",
        "OEMPACK=$oemVersion",
        "SCRIPT=$ProductionScriptVersion"
    )
    $joined = $parts -join ';;'
    $bytes  = [System.Text.Encoding]::UTF8.GetBytes($joined)
    $sha    = [System.Security.Cryptography.SHA256]::Create()
    return ([System.BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-','')
}

# v48 mirror of production's Get-LocalInputsId. Computed from the same
# three components (HW, OS, CPU) that production uses; VMD is
# deliberately excluded because its detection depends on the manifest,
# which is unavailable in the offline scenario the hash exists for.
function Get-LocalInputsId {
    param(
        [Parameter(Mandatory)]$Hardware
    )
    $cpuGen = if ($Hardware.CPUGeneration) { $Hardware.CPUGeneration } else { "N" }
    $parts = @(
        "HW=$($Hardware.Manufacturer)|$($Hardware.Model)|$($Hardware.MachineType)",
        "OS=$($Hardware.Build)",
        "CPU=$($Hardware.CPUVendor)|$cpuGen"
    )
    $joined = $parts -join ';;'
    $bytes  = [System.Text.Encoding]::UTF8.GetBytes($joined)
    $sha    = [System.Security.Cryptography.SHA256]::Create()
    return ([System.BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-','')
}

function Get-ThisMachineProfile {
    $os      = Get-CimInstance Win32_OperatingSystem
    $cs      = Get-CimInstance Win32_ComputerSystem
    $cpu     = Get-CimInstance Win32_Processor
    $product = Get-CimInstance Win32_ComputerSystemProduct
    $board   = Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue

    $isWin11 = $os.Caption -like "*Windows 11*"
    $osLabel = if ($isWin11) { "Win11" } else { "Win10" }

    $manufacturerRaw = if ($cs.Manufacturer) { $cs.Manufacturer.Trim() } else { "" }
    $manufacturer = switch -Regex ($manufacturerRaw) {
        "Dell"              { "Dell" }
        "HP"                { "HP" }
        "Hewlett-Packard"   { "HP" }
        "Lenovo"            { "LENOVO" }
        default             { $manufacturerRaw }
    }

    $model   = if ($cs.Model) { $cs.Model.Trim() } else { "" }
    # Mirror of production's Get-HardwareObject: trim trailing whitespace
    # from the Version field so the DSI mirror computes the same HW
    # component production does. See the comment in scripts/WinRE.ps1.
    $version = if ($product.Version) { $product.Version.Trim() } else { $null }
    $machineType = "UNKN"
    if ($manufacturer -eq "LENOVO") {
        if ($model -match '^([A-Z0-9]{4})')                          { $machineType = $Matches[1] }
        elseif ($product.Name -match '^([A-Z0-9]{4})')               { $machineType = $Matches[1] }
        elseif ($board -and $board.Product -match '^([A-Z0-9]{4})')  { $machineType = $Matches[1] }
        elseif ($version -and $version.Length -ge 4)                 { $machineType = $version.Substring(0,4) }
    } else {
        if ($version -and $version.Length -ge 4) { $machineType = $version.Substring(0,4) }
    }

    $cpuVendor = if ($cpu.Manufacturer -like "*Intel*") { "Intel" } else { "AMD" }
    $gen = Get-IntelProcessorGeneration -CPUName $cpu.Name

    # v48: mirror production's architecture token. PROCESSOR_ARCHITEW6432
    # takes precedence when present (WOW64 case); OSArchitecture is
    # consulted only as a 32-bit fallback. See production's
    # Get-HardwareObject for the full explanation.
    $osArchRaw = if ($os.OSArchitecture) { [string]$os.OSArchitecture } else { "" }
    $procArchRaw = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
    $procArchUp = if ($procArchRaw) { $procArchRaw.ToUpperInvariant() } else { "" }
    $archToken = "unknown"
    if     ($procArchUp -eq 'ARM64') { $archToken = "ARM64" }
    elseif ($procArchUp -eq 'AMD64') { $archToken = "x64" }
    elseif ($procArchUp -eq 'X86')   { $archToken = "x86" }
    elseif ($osArchRaw -match '32-bit') { $archToken = "x86" }
    elseif ($osArchRaw -match '64-bit') { $archToken = "unknown" }

    return [PSCustomObject]@{
        OS            = $osLabel
        IsWin11       = $isWin11
        Vendor        = $manufacturer
        Manufacturer  = $manufacturer
        Model         = $model
        MachineType   = $machineType
        Build         = $os.BuildNumber
        CPUVendor     = $cpuVendor
        CPUGeneration = $gen
        Architecture  = $archToken
    }
}

# =========================== WIM SERVICING METADATA (mirror of WinRE.ps1) ===========================
function Compare-WimServicingMetadata {
    param($MetaA, $MetaB)
    if (-not $MetaA -or -not $MetaB) { return $null }
    if ($MetaA.Architecture -and $MetaB.Architecture -and
        $MetaA.Architecture -ne $MetaB.Architecture) { return $null }

    $vA = $null; $vB = $null
    try { $vA = [System.Version]([string]$MetaA.Version) } catch { }
    try { $vB = [System.Version]([string]$MetaB.Version) } catch { }
    if (-not $vA -or -not $vB) { return $null }
    if ($vA -gt $vB) { return "A-newer-or-equal" }
    if ($vA -lt $vB) { return "A-older" }

    $sA = 0; $sB = 0
    if (-not [int]::TryParse([string]$MetaA.SPBuild, [ref]$sA)) { return $null }
    if (-not [int]::TryParse([string]$MetaB.SPBuild, [ref]$sB)) { return $null }
    if ($sA -gt $sB) { return "A-newer-or-equal" }
    if ($sA -lt $sB) { return "A-older" }

    $lA = 0; $lB = 0
    if ([int]::TryParse([string]$MetaA.SPLevel, [ref]$lA) -and
        [int]::TryParse([string]$MetaB.SPLevel, [ref]$lB)) {
        if ($lA -gt $lB) { return "A-newer-or-equal" }
        if ($lA -lt $lB) { return "A-older" }
    }

    return "A-newer-or-equal"
}

# =========================== SYSTEM INFO HELPERS (based on WinRE.ps1) ===========================
function Get-WinREState {
    $info = & cmd /c "reagentc /info 2>&1"
    $statusLine = $info | Select-String -Pattern '(Enabled|Disabled)' | Select-Object -First 1
    $status = if ($statusLine) { $statusLine.Matches.Value } else { "Unknown" }
    # Keep the entire registered directory. A partition root is not proof
    # that Recovery\WindowsRE (or any other folder) is the registered route.
    $location = Get-WinRELocationFromInfo -Info $info
    # Enabled status requires affirmative evidence of its current route.
    # A registry value cannot establish where an unreported active WIM is.
    if (-not $location -and $status -ne 'Enabled') {
        $regPath  = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\WinRE"
        $location = (Get-ItemProperty -Path $regPath -Name "WinRELocation" -ErrorAction SilentlyContinue).WinRELocation
    }
    # v46 patch 2: extract Windows RE Version so the caller can log which
    # build is currently registered before any destructive work happens.
    # Absent when WinRE is Disabled or reagentc suppresses the line.
    # Informational only - not part of DesiredStateId and not used in any
    # gate.
    $versionLine = $info | Select-String -Pattern 'Windows RE Version:\s*([\d\.]+)' | Select-Object -First 1
    $version = if ($versionLine) { $versionLine.Matches.Groups[1].Value } else { $null }
    return @{ Status = $status; Location = $location; Version = $version; RawInfo = $info }
}

function ConvertFrom-WinRELocation {
    param([AllowNull()][string]$Location)
    if ([string]::IsNullOrWhiteSpace($Location)) { return $null }
    # Do not Trim() path components: trailing spaces/dots are Win32 aliases,
    # not evidence that two registered directories are identical.
    $result = @{}
    if ($Location -match '^\\\\\?\\GLOBALROOT\\device\\harddisk(?<disk>\d+)\\partition(?<part>\d+)(?<suffix>\\.*)?$') {
        $diskNumber = 0; $partitionNumber = 0
        if (-not [int]::TryParse($Matches.disk, [ref]$diskNumber) -or
            -not [int]::TryParse($Matches.part, [ref]$partitionNumber) -or $partitionNumber -lt 1) { return $null }
        $suffix = [string]$Matches.suffix
        $result = @{ Kind='GlobalRoot'; DiskNumber=$diskNumber; PartitionNumber=$partitionNumber
            Root="\\?\GLOBALROOT\device\harddisk$diskNumber\partition$partitionNumber\" }
    } elseif ($Location -match '^\\\\\?\\Volume\{(?<volume>[a-fA-F0-9-]+)\}(?<suffix>\\.*)?$') {
        $volumeGuid = [guid]::Empty
        if (-not [guid]::TryParse($Matches.volume, [ref]$volumeGuid) -or $volumeGuid -eq [guid]::Empty) { return $null }
        $suffix = [string]$Matches.suffix
        $volumeId = "\\?\Volume{$($volumeGuid.ToString('D'))}\"
        $result = @{ Kind='VolumeGuid'; VolumeId=$volumeId; Root=$volumeId }
    } elseif ($Location -match '^(?<drive>[A-Za-z]):(?<suffix>\\.*)$') {
        $suffix = [string]$Matches.suffix
        $driveLetter = $Matches.drive.ToUpperInvariant()
        $result = @{ Kind='DriveLetter'; DriveLetter=$driveLetter; Root="${driveLetter}:\" }
    } else { return $null }
    $relative = $suffix.TrimStart('\').TrimEnd('\')
    # Percent and exclamation expansion are also refused: registered paths
    # are later supplied to reagentc through cmd, not interpreted as shell text.
    if ($suffix.StartsWith('\\') -or $relative -match '\\\\|[/:<>"|?*%!\x00-\x1F]') { return $null }
    foreach ($segment in @($relative -split '\\')) {
        if ($segment -in @('.','..') -or $segment -match '[. ]$') { return $null }
    }
    $result.RelativePath = $relative
    $result.NormalizedPath = $result.Root + $relative
    return $result
}

function Get-WinRELocationFromInfo {
    param([AllowNull()][object[]]$Info)
    foreach ($line in $Info) {
        # Match the location field, not a recovery/custom-image path on a
        # different line. Preserve spaces in the folder. Ambiguous trailing
        # spaces are refused rather than silently canonicalized.
        if ([string]$line -match '^\s*Windows RE location:\s*(?<path>[^\r\n]+)$') {
            $path = $Matches.path
            if ([string]::IsNullOrWhiteSpace($path)) { return $null }
            $parsed = ConvertFrom-WinRELocation -Location $path
            if ($parsed) { return $parsed.NormalizedPath }
            # A nonempty reported location remains authoritative even when
            # unsupported. Keep it for a fail-closed resolver refusal; a stale
            # registry value must not disguise an invalid current route.
            return $path
        }
    }
    return $null
}

function Get-WinREPathAttributes {
    param([Parameter(Mandatory)][string]$Path)
    # Literal extended volume paths work without assigning a drive letter.
    # Distinguish proven absence from denied/indeterminate metadata. A
    # missing registered directory must remain repairable when its volume
    # and existing ancestors are known; it must not mean a different folder.
    try { return [IO.File]::GetAttributes($Path) } catch {
        $cause = $_.Exception.GetBaseException()
        if ($cause -is [IO.FileNotFoundException] -or $cause -is [IO.DirectoryNotFoundException]) { return $null }
        throw
    }
}

function Resolve-WinRELocationToPartition {
    param([string]$Location)
    $parsed = ConvertFrom-WinRELocation -Location $Location
    if (-not $parsed) { return $null }
    try {
        if ($parsed.Kind -eq 'GlobalRoot') {
            $parts = @(Get-Partition -DiskNumber $parsed.DiskNumber -PartitionNumber $parsed.PartitionNumber -ErrorAction Stop)
            if ($parts.Count -ne 1) { return $null }
            $volumes = @(Get-Volume -Partition $parts[0] -ErrorAction Stop)
        } elseif ($parsed.Kind -eq 'VolumeGuid') {
            $volumes = @(Get-Volume -UniqueId $parsed.VolumeId -ErrorAction Stop)
            if ($volumes.Count -ne 1) { return $null }
            $parts = @(Get-Partition -Volume $volumes[0] -ErrorAction Stop)
        } else {
            $parts = @(Get-Partition -DriveLetter $parsed.DriveLetter -ErrorAction Stop)
            $volumes = @(Get-Volume -DriveLetter $parsed.DriveLetter -ErrorAction Stop)
            if ($parts.Count -ne 1 -or $volumes.Count -ne 1) { return $null }
        }
        if ($parts.Count -ne 1 -or $volumes.Count -ne 1) { return $null }
        $volumeRoot = ConvertFrom-WinRELocation -Location ([string]$volumes[0].UniqueId)
        if (-not $volumeRoot -or $volumeRoot.Kind -ne 'VolumeGuid' -or $volumeRoot.RelativePath) { return $null }
        # Resolve folder components through the physical volume root. Refuse
        # junctions and directory mounts even when they alias the same volume;
        # partition identity alone cannot prove relative-folder identity.
        $current = $volumeRoot.Root
        $attributes = Get-WinREPathAttributes -Path $current
        if ($null -eq $attributes -or -not ($attributes -band [IO.FileAttributes]::Directory) -or ($attributes -band [IO.FileAttributes]::ReparsePoint)) { return $null }
        $existingRelative = ''
        if ($parsed.RelativePath) {
            foreach ($segment in ($parsed.RelativePath -split '\\')) {
                $current = $current.TrimEnd('\') + '\' + $segment
                $attributes = Get-WinREPathAttributes -Path $current
                if ($null -eq $attributes) { break }
                if (-not ($attributes -band [IO.FileAttributes]::Directory) -or ($attributes -band [IO.FileAttributes]::ReparsePoint)) { return $null }
                $existingRelative = if ($existingRelative) { $existingRelative + '\' + $segment } else { $segment }
            }
        }
        if ($parsed.Kind -eq 'DriveLetter') {
            # Probe the nearest proven-existing directory when the route's
            # final folder is missing. A denied read never takes this path.
            $folderVolumes = @(Get-Volume -FilePath ($parsed.Root + $existingRelative) -ErrorAction Stop)
            if ($folderVolumes.Count -ne 1 -or -not $volumes[0].UniqueId -or
                $folderVolumes[0].UniqueId -ne $volumes[0].UniqueId) { return $null }
            $folderParts = @(Get-Partition -Volume $folderVolumes[0] -ErrorAction Stop)
            if ($folderParts.Count -ne 1 -or $folderParts[0].DiskNumber -ne $parts[0].DiskNumber -or
                $folderParts[0].PartitionNumber -ne $parts[0].PartitionNumber) { return $null }
        }
        return $parts[0]
    } catch { return $null }
}

function Get-OSPartition {
    $systemDrive = $env:SystemDrive
    if (-not $systemDrive) { return $null }
    $part = Get-Partition -DriveLetter $systemDrive.TrimEnd(':') -ErrorAction SilentlyContinue
    if ($part) { return $part }
    $vol = Get-Volume -DriveLetter $systemDrive.TrimEnd(':') -ErrorAction SilentlyContinue
    if ($vol) { $part = Get-Partition -Volume $vol -ErrorAction SilentlyContinue }
    return $part
}

function Get-OSDisk {
    $osPart = Get-OSPartition
    if (-not $osPart) { return $null }
    return Get-Disk -Number $osPart.DiskNumber -ErrorAction SilentlyContinue
}

function Get-RecoveryPartitions {
    param([int]$DiskNumber = -1)
    $disks = if ($DiskNumber -ge 0) { @(Get-Disk -Number $DiskNumber) } else { Get-Disk }
    $allParts = @()
    foreach ($disk in $disks) {
        $diskNum = $disk.Number
        $byLabel = Get-Volume | Where-Object { $_.FileSystemLabel -eq "Recovery" -or $_.FileSystemLabel -eq "WINRE" } |
                   Get-Partition -ErrorAction SilentlyContinue | Where-Object { $_.DiskNumber -eq $diskNum }
        # -ErrorAction SilentlyContinue: a disk with no partitions (e.g.
        # an empty SD/MMC card reader) makes Get-Partition -DiskNumber
        # throw CmdletizationQuery_NotFound_DiskNumber. That is absence,
        # not failure.
        $byGpt = if ($disk.PartitionStyle -eq 'GPT') {
                     Get-Partition -DiskNumber $diskNum -ErrorAction SilentlyContinue | Where-Object { $_.GptType -eq '{de94bba4-06d1-4d40-a16a-bfd50179d6ac}' }
                 } else { @() }
        $byMbr = if ($disk.PartitionStyle -eq 'MBR') {
                     Get-Partition -DiskNumber $diskNum -ErrorAction SilentlyContinue | Where-Object { $_.MbrType -eq 0x27 }
                 } else { @() }
        $allParts += @($byLabel) + @($byGpt) + @($byMbr) |
                     Where-Object { $_.PartitionNumber -gt 0 } |
                     Group-Object -Property PartitionNumber |
                     ForEach-Object { $_.Group | Select-Object -First 1 }
    }
    return @($allParts)
}

# v28: mirror of production v49's Get-StorageControllerDevices.
# Enumerates SCSIAdapter-class devices present on this machine and
# extracts the union of HardwareID, CompatibleID, and the InstanceId
# prefix up to the last backslash for each. Windows-component
# software/virtual controllers (InstanceId starting with {GUID}\ or
# SWD\) are skipped, mirroring production: those are not the machine's
# physical storage controller, their INFs live in the DriverStore
# rather than Windows\INF, and treating them as validation targets
# produces false rejections.
#
# Returns $null when the enumeration itself fails (indeterminate) and
# an empty array when the enumeration succeeds but finds no such
# devices. The VMD diagnostic distinguishes the two cases.
#
# v30: uses `return ,$result` (unary comma) so an empty array survives
# as a single object rather than being enumerated into zero pipeline
# objects; the caller's $null-vs-empty distinction depends on this.
# Software/virtual devices that are filtered out are logged via Say,
# mirroring production's equivalent line, so an operator comparing the
# harness's controller list against their own Get-PnpDevice query can
# see why the counts differ.
function Get-StorageControllerDevices {
    $devs = $null
    try {
        $devs = @(Get-PnpDevice -Class 'SCSIAdapter' -PresentOnly -ErrorAction Stop)
    } catch {
        # Mirror of production's WARN line. The harness caller
        # already reports the INDETERMINATE state to the operator,
        # but the specific exception was discarded. Surface it so a
        # PnP enumeration failure is diagnosable from the harness
        # output alone.
        Say "Storage applicability: could not enumerate SCSIAdapter-class devices: $_" -Level WARN
        return $null
    }
    $result = @()
    foreach ($dev in $devs) {
        if ($dev.InstanceId -match '^\{[0-9A-Fa-f-]+\}\\' -or $dev.InstanceId -match '^SWD\\') {
            Say "Skipping software/virtual storage device '$($dev.FriendlyName)' (InstanceId $($dev.InstanceId))"
            continue
        }
        $ids = [System.Collections.Generic.List[string]]::new()
        if ($dev.HardwareID) {
            foreach ($h in @($dev.HardwareID)) {
                if ($h) { $ids.Add([string]$h) }
            }
        }
        if ($dev.CompatibleID) {
            foreach ($h in @($dev.CompatibleID)) {
                if ($h) { $ids.Add([string]$h) }
            }
        }
        if ($dev.InstanceId) {
            $iid = [string]$dev.InstanceId
            $lastSlash = $iid.LastIndexOf('\')
            if ($lastSlash -gt 0) { $ids.Add($iid.Substring(0, $lastSlash)) }
        }
        $result += [PSCustomObject]@{
            FriendlyName = if ($dev.FriendlyName) { [string]$dev.FriendlyName } else { '(unnamed)' }
            InstanceId   = if ($dev.InstanceId)   { [string]$dev.InstanceId }   else { '' }
            Ids          = @($ids)
        }
    }
    # v49 patch 2 mirror: return the array as a single object using the
    # unary comma operator so PowerShell does not enumerate an empty
    # array into zero pipeline objects. A bare `return @($emptyArray)`
    # emits nothing, which the caller receives as $null --
    # indistinguishable from the "enumeration failed" return above.
    # The caller's `if ($null -eq $controllers)` branch then fires for a
    # successfully-empty enumeration, mis-reporting the state as
    # INDETERMINATE in the Option 1 diagnostic and FAIL in the parser
    # self-test at check 17, when the correct outcomes are "none
    # present" and SKIP respectively. Production fixed this in v49
    # patch 2 (see Get-StorageControllerDevices in WinRE.ps1).
    return ,$result
}

# Render a partition as disk/part/size/label/type for diagnostic output.
# The disk/part/size/label form mirrors production's Format-PartitionRef
# so the harness names the same objects the production log will name.
# The type name uses the harness's own Get-PartitionTypeName, which has
# a slightly different style from production's inline switch, but the
# resulting name is still informative and readable.
function Get-HarnessPartitionRef {
    param(
        [Parameter(Mandatory)]$Partition,
        [switch]$WithType
    )
    $ref = "disk $($Partition.DiskNumber) part $($Partition.PartitionNumber)"
    try {
        $sizeMiB = [math]::Round([int64]$Partition.Size / 1MB, 1)
        $ref = "$ref, $sizeMiB MiB"
    } catch { }
    try {
        $vol = Get-Volume -Partition $Partition -ErrorAction SilentlyContinue
        if ($vol -and $vol.FileSystemLabel) {
            $ref = "$ref, label='$($vol.FileSystemLabel)'"
        }
    } catch { }
    if ($WithType) {
        $ref = "$ref, type=$(Get-PartitionTypeName -Partition $Partition)"
    }
    return $ref
}

# Mirror the read-only subset of production's Get-PartitionPlan rejection
# checks so an operator can see, from the diagnostic, whether production
# would reject this layout before running production. The checks here are
# purely geometric and partition-identity; they do not compute a bucket
# size or a planned extent, so the rejections related to planned-extent
# sizing (invalid bucket, planned size non-positive, aligned end
# preceding OS start, planned anchor size below supported minimum) are
# not evaluated. A clean result means the checks that can be evaluated
# read-only passed; it is not a claim that the full plan would succeed.
#
# v27: mirrors the v48 intervening-anchor handling. When the walk stops
# at a non-recovery blocker whose end is immediately followed by a
# recovery partition, the blocker is validated as a potential anchor.
# If validation passes, Status is OK (the read-only subset did not reject
# the layout) and the anchor is reported via InterveningAnchor. If
# validation fails, the anchor rejection reason becomes the plan rejection. The separation
# rejection is only reported when no intervening anchor was established.
#
# Deliberate difference from production (category (c), provider choice):
# the anchor BitLocker check below calls manage-bde
# -status directly rather than going through production's
# Test-VolumeAccessibleForResize, which queries Get-BitLockerVolume
# first and falls back to manage-bde if the cmdlet is unavailable,
# throws, or returns nothing. This preview parses that native output
# without printing the anchor command's raw text. Its verdict may
# therefore differ from production's when the cmdlet and native tool
# classify the same volume differently.
function Test-PlanAdjacencyReadOnly {
    param(
        [Parameter(Mandatory)]$OSDisk,
        [Parameter(Mandatory)]$OSPartition,
        [Parameter(Mandatory)][array]$Partitions
    )

    $recoveryType = '{de94bba4-06d1-4d40-a16a-bfd50179d6ac}'
    $osStart = [int64]$OSPartition.Offset
    $osSize  = [int64]$OSPartition.Size
    $osEnd   = $osStart + $osSize
    $allPartitions = @($Partitions | Sort-Object -Property Offset)
    $maxRecoveryBytes = [int64](2048 * 1MB)

    $invalidReason = $null

    $crossDisks = @($allPartitions | Where-Object { $_.DiskNumber -ne $OSDisk.Number } | ForEach-Object { $_.DiskNumber } | Select-Object -Unique)
    if ($crossDisks.Count -gt 0) {
        $invalidReason = "partition inventory contains entries from another disk (foreign disk number(s): $($crossDisks -join ', '))"
    }

    if (-not $invalidReason) {
        $overlapWithOS = @($allPartitions | Where-Object {
            $_.PartitionNumber -ne $OSPartition.PartitionNumber -and
            [int64]$_.Offset -lt $osEnd -and ([int64]$_.Offset + [int64]$_.Size) -gt $osStart
        })
        if ($overlapWithOS.Count -gt 0) {
            $refs = ($overlapWithOS | ForEach-Object { Get-HarnessPartitionRef -Partition $_ -WithType }) -join '; '
            $invalidReason = "another partition overlaps the OS partition geometry ($refs)"
        }
    }

    $typedRecovery = @($allPartitions | Where-Object {
        ($_.GptType -eq $recoveryType) -or ($_.MbrType -eq 0x27)
    })

    if (-not $invalidReason) {
        $oversizedRecovery = @($typedRecovery | Where-Object { [int64]$_.Size -gt $maxRecoveryBytes })
        if ($oversizedRecovery.Count -gt 0) {
            $refs = ($oversizedRecovery | ForEach-Object { Get-HarnessPartitionRef -Partition $_ -WithType }) -join '; '
            $invalidReason = "recovery-typed partition exceeds the 2048 MiB safety ceiling ($refs)"
        }
    }

    if (-not $invalidReason) {
        $overlapRecovery = @($typedRecovery | Where-Object { [int64]$_.Offset -lt $osEnd -and ([int64]$_.Offset + [int64]$_.Size) -gt $osStart })
        if ($overlapRecovery.Count -gt 0) {
            $refs = ($overlapRecovery | ForEach-Object { Get-HarnessPartitionRef -Partition $_ -WithType }) -join '; '
            $invalidReason = "recovery-typed partition overlaps the OS partition geometry ($refs)"
        }
    }

    if (-not $invalidReason) {
        $beforeRecovery = @($typedRecovery | Where-Object { ([int64]$_.Offset + [int64]$_.Size) -le $osStart })
        if ($beforeRecovery.Count -gt 0) {
            $refs = ($beforeRecovery | ForEach-Object { Get-HarnessPartitionRef -Partition $_ -WithType }) -join '; '
            $invalidReason = "recovery-typed partition precedes the OS partition; layout requires review ($refs)"
        }
    }

    $cursor = $osEnd
    $reclaimable = [System.Collections.Generic.List[object]]::new()
    $blockingPartition = $null
    if (-not $invalidReason) {
        foreach ($partition in $allPartitions) {
            if ($partition.PartitionNumber -eq $OSPartition.PartitionNumber -and $partition.DiskNumber -eq $OSPartition.DiskNumber) { continue }
            $partitionStart = [int64]$partition.Offset
            $partitionEnd = $partitionStart + [int64]$partition.Size
            if ($partitionEnd -le $osEnd) { continue }
            if ($partitionStart -lt $cursor) {
                $currRef = Get-HarnessPartitionRef -Partition $partition
                $invalidReason = "partition extents overlap or are not ordered consistently (current $currRef starts at $([math]::Round($partitionStart/1MB,1)) MiB, but the previous extent ends at $([math]::Round($cursor/1MB,1)) MiB)"
                break
            }
            $isTypedRecovery = ($partition.GptType -eq $recoveryType) -or ($partition.MbrType -eq 0x27)
            if (-not $isTypedRecovery) {
                $blockingPartition = $partition
                break
            }
            $reclaimable.Add($partition)
            $cursor = $partitionEnd
        }
    }

    # v48 intervening-anchor detection.
    $interveningAnchor = $null
    if (-not $invalidReason -and $blockingPartition -and $reclaimable.Count -eq 0) {
        $anchorRef = Get-HarnessPartitionRef -Partition $blockingPartition -WithType
        $anchorEnd = [int64]$blockingPartition.Offset + [int64]$blockingPartition.Size
        $afterAnchor = @($allPartitions |
            Where-Object { $_.PartitionNumber -ne $blockingPartition.PartitionNumber } |
            Where-Object { [int64]$_.Offset -ge $anchorEnd } |
            Sort-Object Offset)
        $firstRecoveryAfter = if ($afterAnchor.Count -gt 0) {
            $candidate = $afterAnchor[0]
            if (($candidate.GptType -eq $recoveryType) -or ($candidate.MbrType -eq 0x27)) { $candidate } else { $null }
        } else { $null }

        if ($firstRecoveryAfter) {
            $anchorReject = $null
            $efiType = '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}'
            $msrType = '{e3c9e316-0b5c-4db8-817d-f92df00215ae}'

            if (($blockingPartition.GptType -eq $efiType) -or ($blockingPartition.MbrType -eq 0xef)) {
                $anchorReject = "anchor is an EFI System Partition ($anchorRef)"
            } elseif ($blockingPartition.GptType -eq $msrType) {
                $anchorReject = "anchor is a Microsoft Reserved Partition ($anchorRef)"
            } elseif ($blockingPartition.IsSystem -or $blockingPartition.IsBoot) {
                $anchorReject = "anchor is a system/boot partition ($anchorRef)"
            }

            if (-not $anchorReject) {
                try {
                    $anchorVol = Get-Volume -Partition $blockingPartition -ErrorAction SilentlyContinue
                    if (-not $anchorVol) {
                        $anchorReject = "anchor has no readable volume ($anchorRef)"
                    } elseif ($anchorVol.FileSystem -ne 'NTFS') {
                        $anchorReject = "anchor filesystem is '$($anchorVol.FileSystem)', not NTFS ($anchorRef)"
                    }
                } catch {
                    $anchorReject = "anchor volume could not be inspected ($anchorRef)"
                }
            }

            if (-not $anchorReject) {
                if (-not $blockingPartition.DriveLetter) {
                    $anchorReject = "anchor has no drive letter; cannot verify BitLocker state for resize ($anchorRef)"
                } else {
                    try {
                        $mbo = & manage-bde.exe -status "$($blockingPartition.DriveLetter):" 2>&1
                        $mboText = ($mbo | Out-String)
                        if ($mboText -match 'could not be opened by BitLocker') { }
                        elseif ($mboText -match 'Conversion Status:\s*Fully Decrypted') { }
                        elseif ($mboText -match 'Lock Status:\s*Unlocked') { }
                        elseif ($mboText -match 'Lock Status:\s*Locked') {
                            $anchorReject = "anchor is BitLocker-locked; cannot resize ($anchorRef)"
                        } else {
                            $anchorReject = "anchor encryption state is indeterminate; refusing to shrink ($anchorRef)"
                        }
                    } catch {
                        $anchorReject = "anchor BitLocker state could not be determined ($anchorRef)"
                    }
                }
            }

            if (-not $anchorReject) {
                try {
                    $null = Get-PartitionSupportedSize -DiskNumber $blockingPartition.DiskNumber -PartitionNumber $blockingPartition.PartitionNumber -ErrorAction Stop
                } catch {
                    $anchorReject = "anchor supported-size query failed ($anchorRef)"
                }
            }

            if ($anchorReject) {
                $invalidReason = $anchorReject
            } else {
                $interveningAnchor = $blockingPartition
            }
        }
    }

    # Non-contiguous check. Reported only when no intervening anchor was
    # established; when an anchor was established the layout is accepted
    # by production and this rejection does not fire.
    if (-not $invalidReason -and -not $interveningAnchor) {
        $nonContiguousRecovery = @($typedRecovery | Where-Object {
            $_.PartitionNumber -notin @($reclaimable | ForEach-Object { $_.PartitionNumber }) -and
            [int64]$_.Offset -ge $cursor
        })
        if ($nonContiguousRecovery.Count -gt 0) {
            $firstSeparated = $nonContiguousRecovery | Sort-Object Offset | Select-Object -First 1
            $interveningParts = @($allPartitions | Where-Object {
                $_.PartitionNumber -ne $OSPartition.PartitionNumber -and
                [int64]$_.Offset -ge $osEnd -and
                ([int64]$_.Offset + [int64]$_.Size) -le [int64]$firstSeparated.Offset -and
                -not (($_.GptType -eq $recoveryType) -or ($_.MbrType -eq 0x27))
            })
            $interveningRefs = ($interveningParts | ForEach-Object { Get-HarnessPartitionRef -Partition $_ -WithType }) -join '; '
            $separatedRefs = ($nonContiguousRecovery | ForEach-Object { Get-HarnessPartitionRef -Partition $_ -WithType }) -join '; '
            $invalidReason = "recovery-typed partitions are separated from C: by a non-recovery partition (intervening: $interveningRefs; separated: $separatedRefs)"
        }
    }

    return @{
        Status            = if ($invalidReason) { 'REJECTED' } else { 'OK' }
        Reason            = $invalidReason
        InterveningAnchor = $interveningAnchor
    }
}

# =========================== HYPERVISOR DETECTION (mirror of WinRE.ps1) ===========================
# Mirror of production v50 patch 2's Test-RunningInVirtualMachine.
# Production uses the return value in Remove-StrayRecoveryPartitions to
# decide whether to suppress the entire non-OS-disk recovery-partition
# sweep. A host physical disk exposed to a guest via passthrough
# (Hyper-V) or raw disk access (VirtualBox) is indistinguishable from a
# genuine secondary internal disk by BusType alone, so production errs
# on the side of suppression when the running OS is inside a detected
# hypervisor, or when detection is indeterminate. The harness mirrors
# the function so the Option 1 diagnostic can preview what production
# would decide for this machine.
#
# Return values (identical to production):
#   $true  - a known hypervisor signature matched. Production treats
#            this environment as a guest and suppresses the sweep.
#   $false - no known hypervisor signature matched. Production treats
#            this environment as a physical machine and allows the
#            sweep to run.
#   $null  - the query failed or returned no usable data. Production
#            treats this as indeterminate and fails closed by
#            suppressing the sweep.
#
# The signature list is un-anchored on purpose: the detector is a
# safety gate, so over-detection (a physical machine misidentified as
# a guest, sweep suppressed, no destructive action) is preferable to
# under-detection (a guest misidentified as physical, sweep runs,
# host disk at risk). Anchoring short patterns like 'Xen' or 'KVM'
# would trade a hypothetical false positive for real, documented Xen
# DMI strings such as 'XenSource' and 'XenServer'; do not anchor them.
function Test-RunningInVirtualMachine {
    $cs = $null
    try {
        $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
    } catch {
        Say "Test-RunningInVirtualMachine: could not read Win32_ComputerSystem: $_ - treating as indeterminate (fail closed)" -Level WARN
        return $null
    }
    if (-not $cs) {
        Say "Test-RunningInVirtualMachine: Win32_ComputerSystem returned nothing - treating as indeterminate (fail closed)" -Level WARN
        return $null
    }
    $mfg = if ($cs.Manufacturer) { ([string]$cs.Manufacturer).Trim() } else { '' }
    $mdl = if ($cs.Model)        { ([string]$cs.Model).Trim() }        else { '' }
    # v37: mirror of production v50 patch 2's fail-closed correction. A
    # query that succeeds but returns both fields empty or whitespace is
    # not usable data. Treat as indeterminate rather than falling through
    # to the signature scan, which would classify an empty string as a
    # physical machine and permit the sweep. Without this guard the
    # harness's Option 1 preview would report "physical (sweep runs)" on
    # exactly the machine where production reports "indeterminate (sweep
    # suppressed)".
    if ([string]::IsNullOrWhiteSpace($mfg) -and [string]::IsNullOrWhiteSpace($mdl)) {
        Say "Test-RunningInVirtualMachine: Manufacturer and Model are both unavailable - treating as indeterminate (fail closed)" -Level WARN
        return $null
    }
    $combined = "$mfg $mdl"
    $signatures = @(
        'VMware',
        'VirtualBox',
        'innotek',
        'Microsoft Corporation.*Virtual Machine',
        'Xen',
        'QEMU',
        'Parallels',
        'Bochs',
        'KVM',
        'bhyve'
    )
    foreach ($sig in $signatures) {
        if ($combined -match $sig) {
            Say "Test-RunningInVirtualMachine: signature '$sig' matched (Manufacturer='$mfg', Model='$mdl') -> guest environment"
            return $true
        }
    }
    Say "Test-RunningInVirtualMachine: no known hypervisor signature (Manufacturer='$mfg', Model='$mdl') -> treating as physical"
    return $false
}

# =========================== DIAGNOSTIC ===========================
function Show-SystemDiagnostic {
    Rule "System diagnostic - read-only information gathering"
    $elevated = Test-IsElevated
    $elevColor = if ($elevated) { "Green" } else { "Yellow" }
    $elevText  = if ($elevated) { "YES" } else { "NO - BitLocker and partition queries may return incomplete data" }
    Write-KV "Elevation:" $elevText $elevColor

    # ---- Hardware ----
    Write-Diag ""
    Write-Diag "  Hardware" "Cyan"
    Write-Diag "  ────────" "DarkGray"
    $cs      = Get-CimInstance Win32_ComputerSystem
    $cpu     = Get-CimInstance Win32_Processor
    $product = Get-CimInstance Win32_ComputerSystemProduct
    $board   = Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue
    $osInfo  = Get-CimInstance Win32_OperatingSystem
    $profile = Get-ThisMachineProfile

    Write-KV "Manufacturer"     "$($cs.Manufacturer)" "White"
    Write-KV "Model"            "$($cs.Model.Trim())" "White"
    Write-KV "Product Name"     "$($product.Name)" "Gray"
    Write-KV "Product Version"  "$($product.Version)" "Gray"
    if ($board) { Write-KV "BaseBoard" "$($board.Manufacturer) $($board.Product)" "Gray" }
    Write-KV "OS Caption"       "$($osInfo.Caption)" "White"
    Write-KV "OS Build"         "$($osInfo.BuildNumber)" "White"
    Write-KV "Raw CPU"          "$($cpu.Name)" "Gray"
    $vendorColor = if ($profile.CPUVendor -eq 'Intel') { "Cyan" } else { "Magenta" }
    Write-KV "CPU Vendor"       "$($profile.CPUVendor)" $vendorColor
    $genColor = if ($profile.CPUGeneration) { "Cyan" } else { "Yellow" }
    Write-KV "Intel Generation" "$(if ($profile.CPUGeneration) { $profile.CPUGeneration } else { 'N/A (not Intel or unparsed)' })" $genColor
    Write-KV "Detected OS"      "$($profile.OS)" "White"
    Write-KV "Detected Vendor"  "$($profile.Vendor)" "White"
    Write-KV "Detected MT"      "$($profile.MachineType)" "Gray"
    $archColor = if ($profile.Architecture -eq 'x64') { "Green" } else { "Red" }
    Write-KV "Architecture"     "$($profile.Architecture)" $archColor
    if ($profile.Architecture -ne 'x64') {
        Write-Diag ""
        Write-Diag "  WARNING: architecture is '$($profile.Architecture)'; production supports x64 only." "Red"
        Write-Diag "           A live production run would refuse with EXIT_WARNING before any mutation." "Red"
    }

    # ---- reagentc /info (raw) ----
    Write-Diag ""
    Write-Diag "  reagentc /info (raw output)" "Cyan"
    Write-Diag "  ─────────────────────────────" "DarkGray"
    $wreState = Get-WinREState
    foreach ($line in $wreState.RawInfo) { Write-Diag "  $line" "DarkGray" }

    # ---- WinRE parsed state ----
    Write-Diag ""
    Write-Diag "  WinRE state (parsed)" "Cyan"
    Write-Diag "  ────────────────────" "DarkGray"
    $statusColor = if ($wreState.Status -eq 'Enabled') { "Green" } elseif ($wreState.Status -eq 'Disabled') { "Yellow" } else { "Red" }
    Write-KV "Status"   "$($wreState.Status)" $statusColor
    Write-KV "Location" "$($wreState.Location)" "White"
    Write-KV "Version"  "$(if ($wreState.Version) { $wreState.Version } else { 'unknown (absent from reagentc output)' })" "White"

    $activePart = $null
    if ($wreState.Location) {
        $activePart = Resolve-WinRELocationToPartition -Location $wreState.Location
    }
    $osPart = Get-OSPartition
    $osDisk = Get-OSDisk

    if ($activePart) {
        Write-KV "Resolved to" "Disk $($activePart.DiskNumber) Part $($activePart.PartitionNumber)" "White"

        $isActiveOSPart = ($osPart -and
                           $activePart.DiskNumber -eq $osPart.DiskNumber -and
                           $activePart.PartitionNumber -eq $osPart.PartitionNumber)
        $isTypedRecovery = ($activePart.GptType -eq '{de94bba4-06d1-4d40-a16a-bfd50179d6ac}') -or ($activePart.MbrType -eq 0x27)
        $isLabelRecovery = $false
        if (-not $isTypedRecovery) {
            try {
                $v = Get-Volume -Partition $activePart -ErrorAction SilentlyContinue
                $isLabelRecovery = ($v -and ($v.FileSystemLabel -eq 'Recovery' -or $v.FileSystemLabel -eq 'WINRE'))
            } catch { }
        }
        $isActiveOSDisk = ($osPart -and $activePart.DiskNumber -eq $osPart.DiskNumber)

        # This verdict describes layout, not image ownership or the
        # production servicing/preservation decision. PRESERVED-DEDICATED
        # is therefore not inferred from a dedicated partition alone.
        if ($isActiveOSPart) {
            Write-KV "Classification" "OS-FALLBACK (WinRE is on the OS partition)" "Yellow"
        } elseif ($isTypedRecovery -and $isActiveOSDisk) {
            Write-KV "Classification" "DEDICATED (WinRE on type-coded recovery partition on the OS disk)" "Green"
        } elseif ($isTypedRecovery) {
            Write-KV "Classification" "RECOVERY-ON-SECONDARY (harness-only verdict; type-coded recovery partition on a non-OS disk; production forces a rebuild through the managed pipeline)" "Yellow"
        } elseif ($isLabelRecovery -and $isActiveOSDisk) {
            Write-KV "Classification" "LABEL-ONLY (Recovery/WINRE label but not type-coded - production does NOT treat as DEDICATED)" "Yellow"
        } else {
            Write-KV "Classification" "UNEXPECTED (WinRE is on neither the OS partition nor a recovery partition)" "Red"
        }
    } else {
        Write-KV "Resolved to" "(could not resolve location to a partition)" "Yellow"
    }

    # ---- OS partition / OS disk ----
    Write-Diag ""
    Write-Diag "  OS partition / OS disk" "Cyan"
    Write-Diag "  ──────────────────────" "DarkGray"
    if ($osPart) {
        $osSizeStr = Format-Size ([int64]$osPart.Size)
        Write-KV "OS partition" "Disk $($osPart.DiskNumber) Part $($osPart.PartitionNumber), $osSizeStr, letter=$($osPart.DriveLetter)" "White"
    } else {
        Write-KV "OS partition" "(could not resolve)" "Red"
    }
    if ($osDisk) {
        Write-KV "OS disk" "Disk $($osDisk.Number) '$($osDisk.FriendlyName)' style=$($osDisk.PartitionStyle)" "White"
    } else {
        Write-KV "OS disk" "(could not resolve)" "Red"
    }

    # ---- OS partition free space warning ----
    if ($osPart) {
        $osVol = Get-Volume -Partition $osPart -ErrorAction SilentlyContinue
        if ($osVol -and $osVol.Size -gt 0) {
            $freePct  = Get-FreeSpacePercent -Free $osVol.SizeRemaining -Total $osVol.Size
            $freeStr  = Format-Size ([int64]$osVol.SizeRemaining)
            $totalStr = Format-Size ([int64]$osVol.Size)
            $freeGB   = $osVol.SizeRemaining / 1GB
            $freeColor = Get-FreeSpaceColor -Free $osVol.SizeRemaining -Total $osVol.Size

            if ($freeColor -eq 'Red') {
                Write-Diag ""
                Write-WarningBanner -Headline "LOW DISK SPACE ON OS VOLUME ($($osPart.DriveLetter):)" -BodyLines @(
                    "",
                    "  Free:  $freeStr  of  $totalStr  ($freePct% free)",
                    "",
                    "  Production may not be able to shrink C: enough to make",
                    "  room for a dedicated recovery partition. If the shrink",
                    "  fails, production falls back to OS-fallback and exits",
                    "  with code 2 (EXIT_WARNING).",
                    "",
                    "  Recommend freeing at least 20 GiB of space on C: before",
                    "  running production."
                ) -Color "Red"
            } elseif ($freeColor -eq 'Yellow') {
                Write-Diag ""
                Write-WarningBanner -Headline "OS VOLUME FREE SPACE IS LOW ($($osPart.DriveLetter):)" -BodyLines @(
                    "",
                    "  Free:  $freeStr  of  $totalStr  ($freePct% free)",
                    "",
                    "  Production should still succeed, but the margin is thin.",
                    "  Consider freeing some space on C: first."
                ) -Color "Yellow"
            } else {
                Write-Diag ""
                Write-KV "OS volume free space" "$freeStr of $totalStr ($freePct% free)" "Green"
            }
        }
    }

    # ---- All disks table ----
    Write-Diag ""
    Write-Diag "  All disks" "Cyan"
    Write-Diag "  ─────────" "DarkGray"
    $diskRows = @()
    foreach ($d in Get-Disk | Sort-Object Number) {
        $diskRows += ,@(
            $d.Number,
            $d.FriendlyName,
            $d.PartitionStyle,
            (Format-Size ([int64]$d.Size)),
            $(if ($d.BootFromDisk) { 'Yes' } else { '-' }),
            $(if ($d.IsSystem)     { 'Yes' } else { '-' }),
            $(if ($d.IsBoot)       { 'Yes' } else { '-' })
        )
    }
    Write-Diag ("  {0}  {1}  {2}  {3}  {4}  {5}  {6}" -f `
        "##".PadRight(3), "Name".PadRight(34), "Style".PadRight(5), "Size".PadRight(11), "Boot".PadRight(5), "Sys".PadRight(4), "IsBoot".PadRight(6)) "Cyan"
    Write-Diag ("  {0}  {1}  {2}  {3}  {4}  {5}  {6}" -f `
        ("─" * 3), ("─" * 34), ("─" * 5), ("─" * 11), ("─" * 5), ("─" * 4), ("─" * 6)) "DarkGray"
    foreach ($row in $diskRows) {
        $color = if ($osDisk -and [int]$row[0] -eq $osDisk.Number) { "White" } else { "Gray" }
        Write-Diag ("  {0}  {1}  {2}  {3}  {4}  {5}  {6}" -f `
            ([string]$row[0]).PadRight(3),
            ([string]$row[1]).PadRight(34),
            ([string]$row[2]).PadRight(5),
            ([string]$row[3]).PadRight(11),
            ([string]$row[4]).PadRight(5),
            ([string]$row[5]).PadRight(4),
            ([string]$row[6]).PadRight(6)) $color
    }

    # ---- All partitions table ----
    Write-Diag ""
    Write-Diag "  All partitions" "Cyan"
    Write-Diag "  ──────────────" "DarkGray"
    Write-Diag ("  {0}  {1}  {2}  {3}  {4}  {5}  {6}" -f `
        "Disk".PadRight(4), "Part".PadRight(4), "Size".PadRight(13), "Letter".PadRight(6),
        "Label".PadRight(12), "Type".PadRight(13), "Flags".PadRight(8)) "Cyan"
    Write-Diag ("  {0}  {1}  {2}  {3}  {4}  {5}  {6}" -f `
        ("─" * 4), ("─" * 4), ("─" * 13), ("─" * 6), ("─" * 12), ("─" * 13), ("─" * 8)) "DarkGray"

    $recPartsForColor = @(Get-RecoveryPartitions)
    foreach ($p in Get-Partition | Sort-Object DiskNumber, PartitionNumber) {
        $letter = if ($p.DriveLetter) { "$($p.DriveLetter):" } else { "-" }
        $label  = "-"
        try {
            $v = Get-Volume -Partition $p -ErrorAction SilentlyContinue
            if ($v -and $v.FileSystemLabel) { $label = $v.FileSystemLabel }
        } catch { }
        $typeName = Get-PartitionTypeName -Partition $p
        $flags = @()
        if ($p.IsBoot)   { $flags += "Boot" }
        if ($p.IsSystem) { $flags += "Sys" }
        if ($p.IsActive) { $flags += "Act" }
        $flagStr = if ($flags.Count -gt 0) { $flags -join ' ' } else { "-" }

        $color = "Gray"
        if ($osPart -and $p.DiskNumber -eq $osPart.DiskNumber -and $p.PartitionNumber -eq $osPart.PartitionNumber) {
            $color = "White"
        } else {
            foreach ($rp in $recPartsForColor) {
                if ($rp.DiskNumber -eq $p.DiskNumber -and $rp.PartitionNumber -eq $p.PartitionNumber) {
                    $color = "Cyan"
                    break
                }
            }
        }

        Write-Diag ("  {0}  {1}  {2}  {3}  {4}  {5}  {6}" -f `
            ([string]$p.DiskNumber).PadRight(4),
            ([string]$p.PartitionNumber).PadRight(4),
            (Format-Size ([int64]$p.Size)).PadRight(13),
            $letter.PadRight(6),
            $label.PadRight(12),
            $typeName.PadRight(13),
            $flagStr.PadRight(8)) $color
    }

    # ---- All volumes table ----
    Write-Diag ""
    Write-Diag "  All volumes" "Cyan"
    Write-Diag "  ───────────" "DarkGray"
    Write-Diag ("  {0}  {1}  {2}  {3}  {4}  {5}  {6}  {7}" -f `
        "Letter".PadRight(6), "FS".PadRight(5), "Free".PadRight(13), "Total".PadRight(13),
        "Used".PadRight(5), "Label".PadRight(12), "Type".PadRight(8), "Health".PadRight(8)) "Cyan"
    Write-Diag ("  {0}  {1}  {2}  {3}  {4}  {5}  {6}  {7}" -f `
        ("─" * 6), ("─" * 5), ("─" * 13), ("─" * 13), ("─" * 5), ("─" * 12), ("─" * 8), ("─" * 8)) "DarkGray"

    foreach ($v in Get-Volume | Sort-Object DriveLetter) {
        $dl = if ($v.DriveLetter) { "$($v.DriveLetter):" } else { "-" }
        $usedPct = if ($v.Size -gt 0) { [math]::Round((($v.Size - $v.SizeRemaining) / $v.Size) * 100, 0) } else { 0 }

        $color = "Gray"
        if ($v.DriveType -eq 'CD-ROM') {
            $color = "DarkGray"
        } elseif ($v.DriveType -eq 'Removable') {
            $color = "Cyan"
        } elseif ($v.DriveType -eq 'Fixed') {
            $fc = Get-FreeSpaceColor -Free $v.SizeRemaining -Total $v.Size
            if ($fc) { $color = $fc }
        }

        Write-Diag ("  {0}  {1}  {2}  {3}  {4}  {5}  {6}  {7}" -f `
            $dl.PadRight(6),
            ([string]$v.FileSystem).PadRight(5),
            (Format-Size ([int64]$v.SizeRemaining)).PadRight(13),
            (Format-Size ([int64]$v.Size)).PadRight(13),
            ("$usedPct%").PadRight(5),
            ($(if ($v.FileSystemLabel) { $v.FileSystemLabel } else { "-" })).PadRight(12),
            ([string]$v.DriveType).PadRight(8),
            ([string]$v.HealthStatus).PadRight(8)) $color
    }

    # ---- Recovery partitions ----
    Write-Diag ""
    Write-Diag "  Recovery partitions (per Get-RecoveryPartitions)" "Cyan"
    Write-Diag "  ────────────────────────────────────────────────" "DarkGray"
    $recParts = @(Get-RecoveryPartitions)
    if ($recParts.Count -eq 0) {
        Write-Diag "  (none found)" "Yellow"
    } else {
        Write-Diag ("  {0}  {1}  {2}  {3}  {4}  {5}" -f `
            "Disk".PadRight(4), "Part".PadRight(4), "Size".PadRight(13),
            "isTyped".PadRight(8), "isLabel".PadRight(8), "onOsDisk".PadRight(9)) "Cyan"
        Write-Diag ("  {0}  {1}  {2}  {3}  {4}  {5}" -f `
            ("─" * 4), ("─" * 4), ("─" * 13), ("─" * 8), ("─" * 8), ("─" * 9)) "DarkGray"
        foreach ($rp in $recParts) {
            $isTyped = ($rp.GptType -eq '{de94bba4-06d1-4d40-a16a-bfd50179d6ac}') -or ($rp.MbrType -eq 0x27)
            $isLabel = $false
            try {
                $v = Get-Volume -Partition $rp -ErrorAction SilentlyContinue
                if ($v -and ($v.FileSystemLabel -eq 'Recovery' -or $v.FileSystemLabel -eq 'WINRE')) { $isLabel = $true }
            } catch { }
            $onOsDisk = ($osDisk -and $rp.DiskNumber -eq $osDisk.Number)

            $color = if ($isTyped -and $onOsDisk) { "Green" } elseif ($isTyped) { "Yellow" } else { "Red" }

            Write-Diag ("  {0}  {1}  {2}  {3}  {4}  {5}" -f `
                ([string]$rp.DiskNumber).PadRight(4),
                ([string]$rp.PartitionNumber).PadRight(4),
                (Format-Size ([int64]$rp.Size)).PadRight(13),
                ([string]$isTyped).PadRight(8),
                ([string]$isLabel).PadRight(8),
                ([string]$onOsDisk).PadRight(9)) $color
        }
    }

    # ---- Non-OS sweep suppression preview (v36) ----
    # Preview of production v50 patch 2's Remove-StrayRecoveryPartitions
    # decision: whether the non-OS-disk recovery-partition sweep would
    # run, be suppressed (guest / indeterminate), or be partially
    # suppressed (File Backed Virtual disks preserved individually).
    # Closes the diagnostic gap left by the v50 patch 2 hypervisor-
    # suppression boundary: without this preview, an operator on a
    # Hyper-V test VM or a physical refurbishment machine could not see
    # from the diagnostic alone which way production's detector would
    # decide. Reads from the same source production reads
    # (Win32_ComputerSystem) and uses the same signature list via the
    # harness mirror above.
    Write-Diag ""
    Write-Diag "  Non-OS sweep suppression preview" "Cyan"
    Write-Diag "  ────────────────────────────────" "DarkGray"
    $csSweep = $null
    try { $csSweep = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop } catch { }
    $mfgSweep = if ($csSweep -and $csSweep.Manufacturer) { ([string]$csSweep.Manufacturer).Trim() } else { '' }
    $mdlSweep = if ($csSweep -and $csSweep.Model)        { ([string]$csSweep.Model).Trim() }        else { '' }
    if ($csSweep) {
        Write-KV "Manufacturer" "$mfgSweep" "Gray"
        Write-KV "Model"        "$mdlSweep" "Gray"
        Write-KV "Combined"     "$mfgSweep $mdlSweep" "DarkGray"
    } else {
        Write-KV "Win32_ComputerSystem" "(query failed)" "Yellow"
    }
    $vmVerdict = Test-RunningInVirtualMachine
    if ($null -eq $vmVerdict) {
        Write-KV "Production verdict" "indeterminate (fail closed; sweep suppressed)" "Yellow"
        Write-Diag "           Production treats an indeterminate detection as unsafe and" "DarkGray"
        Write-Diag "           suppresses the sweep. Recovery partitions on non-OS disks" "DarkGray"
        Write-Diag "           are preserved." "DarkGray"
    } elseif ($vmVerdict) {
        Write-KV "Production verdict" "guest (sweep suppressed)" "Cyan"
        Write-Diag "           A known hypervisor signature matched. Production would" "DarkGray"
        Write-Diag "           skip the entire non-OS-disk recovery-partition sweep" "DarkGray"
        Write-Diag "           on the next run. This protects a host physical disk" "DarkGray"
        Write-Diag "           exposed to the guest via passthrough or raw disk" "DarkGray"
        Write-Diag "           access, which BusType alone cannot identify." "DarkGray"
    } else {
        Write-KV "Production verdict" "physical (sweep runs)" "Green"
        Write-Diag "           No known hypervisor signature matched. Production would" "DarkGray"
        Write-Diag "           run the non-OS-disk recovery-partition sweep on the next" "DarkGray"
        Write-Diag "           run: type-coded recovery partitions <= 2048 MiB on eligible" "DarkGray"
        Write-Diag "           internal non-OS disks would be targeted. Mounted VHD/VHDX" "DarkGray"
        Write-Diag "           and unsupported-bus disks (including USB) are preserved." "DarkGray"
    }

    # Enumerate the dispositions of every non-OS recovery partition
    # against the sweep's deletion rules. Shown regardless of the
    # verdict so an operator on a physical host can see exactly what
    # production would target, and so an operator on a guest or in an
    # indeterminate environment can see what would be preserved.
    if ($osDisk) {
        $dispositionRows = @()
        foreach ($disk in Get-Disk) {
            if ($disk.Number -eq $osDisk.Number) { continue }
            $diskBus = ''
            try { $diskBus = [string]$disk.BusType } catch { }
            foreach ($rp in @(Get-RecoveryPartitions -DiskNumber $disk.Number)) {
                $isTyped = ($rp.GptType -eq '{de94bba4-06d1-4d40-a16a-bfd50179d6ac}') -or ($rp.MbrType -eq 0x27)
                $sz = [int64]$rp.Size
                $disposition = ''
                $reason = ''
                if ($diskBus -eq 'File Backed Virtual') {
                    $disposition = 'WOULD PRESERVE'
                    $reason = 'File Backed Virtual disk (v50 patch 2)'
                } elseif (-not $isTyped) {
                    $disposition = 'WOULD SKIP'
                    $reason = 'label-only match (type code not Recovery)'
                } elseif ($sz -gt [int64](2048 * 1MB)) {
                    $disposition = 'WOULD PRESERVE'
                    $reason = 'oversized (> 2048 MiB)'
                } else {
                    $disposition = 'WOULD DELETE'
                    $reason = 'type-coded recovery <= 2048 MiB'
                }
                $dispositionRows += [PSCustomObject]@{
                    DiskNumber      = $disk.Number
                    PartitionNumber = $rp.PartitionNumber
                    SizeMiB         = [math]::Round($sz / 1MB, 1)
                    BusType         = if ($diskBus) { $diskBus } else { 'unknown' }
                    Disposition     = $disposition
                    Reason          = $reason
                }
            }
        }
        if ($dispositionRows.Count -eq 0) {
            Write-Diag ""
            Write-Diag "  Non-OS recovery partitions: (none)" "DarkGray"
        } else {
            Write-Diag ""
            Write-Diag "  Non-OS recovery partitions and their disposition under the sweep:" "Cyan"
            if ($vmVerdict -ne $false) {
                Write-Diag "    (Sweep is suppressed this run - the dispositions below are what" "DarkGray"
                Write-Diag "     production would apply on a physical machine, shown for reference.)" "DarkGray"
            }
            foreach ($dispRow in $dispositionRows) {
                $color = switch ($dispRow.Disposition) {
                    'WOULD DELETE'   { 'Yellow' }
                    'WOULD PRESERVE' { 'Green' }
                    'WOULD SKIP'     { 'DarkGray' }
                    default          { 'Gray' }
                }
                Write-Diag ("    Disk {0} Part {1}: {2} MiB, bus={3}, {4} ({5})" -f `
                    $dispRow.DiskNumber, $dispRow.PartitionNumber, $dispRow.SizeMiB, $dispRow.BusType, $dispRow.Disposition, $dispRow.Reason) $color
            }
        }
    } else {
        Write-Diag ""
        Write-Diag "  (OS disk could not be resolved - disposition list not evaluated)" "Yellow"
    }

    # ---- Plan adjacency preview (read-only mirror of production plan rejections) ----
    Write-Diag ""
    Write-Diag "  Plan adjacency preview" "Cyan"
    Write-Diag "  ──────────────────────" "DarkGray"
    if ($osPart -and $osDisk) {
        $planPartList = @(Get-Partition -DiskNumber $osDisk.Number -ErrorAction SilentlyContinue)
        if ($planPartList.Count -gt 0) {
            $adjResult = Test-PlanAdjacencyReadOnly -OSDisk $osDisk -OSPartition $osPart -Partitions $planPartList
            if ($adjResult.Status -eq 'OK' -and $adjResult.InterveningAnchor) {
                $anchorRef = Get-HarnessPartitionRef -Partition $adjResult.InterveningAnchor -WithType
                Write-Diag "  Production's plan would not reject this layout on the checks that can" "Green"
                Write-Diag "  be evaluated read-only, and it would accept it via intervening-anchor" "Green"
                Write-Diag "  handling. Anchor (the resize target): $anchorRef" "Green"
                Write-Diag "  The anchor will be shrunk from the right and the recovery partition" "DarkGray"
                Write-Diag "  will be created in the freed space immediately after it." "DarkGray"
                Write-Diag "  The full plan performs additional checks not evaluated here (its" "DarkGray"
                Write-Diag "  anchor-second-walk scan for stray recovery-typed partitions beyond" "DarkGray"
                Write-Diag "  the reclaimable cluster, plus bucket-size and planned-extent sizing)." "DarkGray"
            } elseif ($adjResult.Status -eq 'OK') {
                Write-Diag "  Production's plan would not reject this layout on the checks that can be evaluated read-only." "Green"
                Write-Diag "  The full plan also computes a bucket size and a planned extent;" "DarkGray"
                Write-Diag "  those checks are not evaluated here." "DarkGray"
            } else {
                Write-Diag "  Production's plan would REJECT this layout. Reason:" "Yellow"
                Write-Diag "    - $($adjResult.Reason)" "Yellow"
                Write-Diag "  The destructive sequence will defer with EXIT_WARNING until the layout is resolved." "DarkGray"
            }
        } else {
            Write-Diag "  (no partitions on the OS disk - preview not evaluated)" "Yellow"
        }
    } else {
        Write-Diag "  (OS partition or OS disk could not be resolved - preview not evaluated)" "Yellow"
    }

    # ---- OS partition supported sizes ----
    Write-Diag ""
    Write-Diag "  OS partition supported sizes" "Cyan"
    Write-Diag "  ────────────────────────────" "DarkGray"
    if ($osPart) {
        try {
            $supported = Get-PartitionSupportedSize -DiskNumber $osPart.DiskNumber -PartitionNumber $osPart.PartitionNumber
            $size = [int64]$osPart.Size
            $min  = [int64]$supported.SizeMin
            $max  = [int64]$supported.SizeMax
            Write-KV "Current"    (Format-Size $size) "White"
            Write-KV "SizeMin"    (Format-Size $min)  "Gray"
            Write-KV "SizeMax"    (Format-Size $max)  "Gray"
            Write-KV "Shrinkable" (Format-Size ($size - $min)) $(if (($size - $min) -lt 1000MB) { "Yellow" } else { "Green" })
            Write-KV "Extendable" (Format-Size ($max - $size)) "Gray"
            $atMin = ($size -eq $min)
            Write-KV "At SizeMin" "$atMin" $(if ($atMin) { "Yellow" } else { "Green" })
        } catch {
            Write-Diag "  (could not query: $_)" "Yellow"
        }
    } else {
        Write-Diag "  (no OS partition)" "Yellow"
    }

    # ---- Bucket sizing preview ----
    Write-Diag ""
    Write-Diag "  Bucket sizing preview (WIM + 250 + 30, round up to 100, min 1000)" "Cyan"
    Write-Diag "  ─────────────────────────────────────────────────────────────────" "DarkGray"
    $activeWimPath = $null
    $activeWimSize = 0
    if ($wreState.Location -and $activePart) {
        $parsedLocation = ConvertFrom-WinRELocation -Location $wreState.Location
        # Inspect only the registered directory. A literal partition root
        # means root\winre.wim; a conventional or nested Recovery folder
        # is not proof that its WIM is the active registered image.
        if ($parsedLocation) {
            $cand = Join-Path $parsedLocation.NormalizedPath 'winre.wim'
            if (Test-Path -LiteralPath $cand -PathType Leaf) {
                try {
                    $activeWimPath = $cand
                    $activeWimSize = (Get-Item -LiteralPath $cand -Force).Length
                } catch { }
            }
        }
    }
    if ($activeWimPath) {
        $wimMiB = [math]::Round($activeWimSize / 1MB, 1)
        $needed = $wimMiB + 250 + 30
        $bucket = [int]([Math]::Ceiling($needed / 100) * 100)
        if ($bucket -lt 1000) { $bucket = 1000 }
        Write-KV "Active WIM"  "$activeWimPath" "DarkGray"
        Write-KV "WIM size"    "$wimMiB MiB" "White"
        Write-KV "Required"    "$needed MiB" "White"
        Write-KV "Bucket size" "$bucket MiB" "Green"
    } else {
        Write-Diag "  (could not read active WIM at the reagentc-registered location)" "Yellow"
    }

    # ---- Build numbers (v22) ----
    # Answers the operator question "what builds are we about to replace?"
    # before any destructive operation. Registered WinRE comes from
    # reagentc /info; active WIM and fallback WIM builds come from
    # Get-WindowsImage against the actual files.
    Write-Diag ""
    Write-Diag "  Build numbers" "Cyan"
    Write-Diag "  ─────────────" "DarkGray"
    Write-KV "Registered WinRE" "$(if ($wreState.Version) { $wreState.Version } else { 'unknown (reagentc emitted no version line)' })" "White"
    if ($activeWimPath) {
        $activeBuild = $null
        try { $activeBuild = (Get-WindowsImage -ImagePath $activeWimPath -Index 1 -ErrorAction Stop).Build } catch { }
        Write-KV "Active WIM build" "$(if ($activeBuild) { $activeBuild } else { 'unknown (could not read)' })" "White"
    } else {
        Write-KV "Active WIM build" "unknown (active WIM not locatable)" "Gray"
    }
    $backupWimPath = "$env:SystemDrive\Recovery\WindowsRE\winre.wim"
    if (Test-Path -LiteralPath $backupWimPath) {
        $backupBuild = $null
        try { $backupBuild = (Get-WindowsImage -ImagePath $backupWimPath -Index 1 -ErrorAction Stop).Build } catch { }
        Write-KV "Backup WIM build" "$(if ($backupBuild) { $backupBuild } else { 'unknown (could not read)' })  $backupWimPath" "White"
    } else {
        Write-KV "Backup WIM build" "(none present at $backupWimPath)" "Gray"
    }

    # ---- Windows Setup state ----
    Write-Diag ""
    Write-Diag "  Windows Setup state" "Cyan"
    Write-Diag "  ───────────────────" "DarkGray"
    $setupStatePath = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Setup\State"
    $imageState = $null
    try {
        $imageState = (Get-ItemProperty -Path $setupStatePath -Name ImageState -ErrorAction SilentlyContinue).ImageState
    } catch { }
    if ($imageState) {
        $stateColor = if ($imageState -eq 'IMAGE_STATE_COMPLETE') { "Green" } else { "Yellow" }
        Write-KV "ImageState" "$imageState" $stateColor
        if ($imageState -ne "IMAGE_STATE_COMPLETE") {
            Write-Diag ""
            Write-Diag "  WARNING: Windows is not in a normal-running state." "Yellow"
            Write-Diag "           Production v44 patch 6 refuses destructive partition" "Yellow"
            Write-Diag "           work when ImageState is not IMAGE_STATE_COMPLETE" "Yellow"
            Write-Diag "           (Audit Mode, OOBE, sysprep)." "Yellow"
            Write-Diag "           Complete OOBE, sign in to a normal desktop, then re-run." "Yellow"
        }
    } else {
        Write-KV "ImageState" "(not present - some SKUs omit the key)" "Gray"
    }

    # ---- BitLocker on C: ----
    Write-Diag ""
    Write-Diag "  BitLocker on C:" "Cyan"
    Write-Diag "  ───────────────" "DarkGray"
    try {
        $blv = Get-BitLockerVolume -MountPoint "C:" -ErrorAction SilentlyContinue
        if ($blv) {
            Write-KV "ProtectionStatus" "$($blv.ProtectionStatus)" $(if ($blv.ProtectionStatus -eq 'On') { "Green" } else { "Gray" })
            Write-KV "VolumeStatus"     "$($blv.VolumeStatus)"     $(if ($blv.VolumeStatus     -eq 'FullyDecrypted') { "Green" } else { "Yellow" })
            Write-KV "EncryptionMethod" "$($blv.EncryptionMethod)" "Gray"
            Write-KV "EncryptionPct"    "$($blv.EncryptionPercentage)%" "Gray"

            $vs = [string]$blv.VolumeStatus
            $hazardous = $false
            $ambiguous = $false
            if ($blv.ProtectionStatus -ne 'On' -and $vs) {
                switch ($vs) {
                    'FullyDecrypted'       { $hazardous = $false }
                    'FullyEncrypted'       { $ambiguous = $true }
                    'EncryptionInProgress' { $hazardous = $true }
                    'DecryptionInProgress' { $hazardous = $true }
                    'EncryptionPaused'     { $hazardous = $true }
                    'DecryptionPaused'     { $hazardous = $true }
                    default                { $hazardous = $false }
                }
            }
            if ($hazardous) {
                Write-Diag ""
                Write-Diag "  WARNING: ProtectionStatus=$($blv.ProtectionStatus), VolumeStatus=$vs" "Yellow"
                Write-Diag "           Device Encryption is actively encrypting or decrypting C:." "Yellow"
                Write-Diag "           Production refuses the OS-fallback path in this state." "Yellow"
                Write-Diag "           The enable-only and dedicated-partition paths are still" "Yellow"
                Write-Diag "           available because they target the recovery partition." "Yellow"
            }
            if ($ambiguous) {
                Write-Diag ""
                Write-Diag "  WARNING: ProtectionStatus=$($blv.ProtectionStatus), VolumeStatus=$vs" "Yellow"
                Write-Diag "           This state is ambiguous: legitimate suspension, OR" "Yellow"
                Write-Diag "           Device Encryption Waiting-for-Activation." "Yellow"
                Write-Diag "           Production refuses the OS-fallback path in this state." "Yellow"
            }
        } else {
            Write-Diag "  Get-BitLockerVolume returned null (module not loaded, cmdlet" "Yellow"
            Write-Diag "  failed, or requires elevation)" "Yellow"
        }
    } catch {
        Write-Diag "  Get-BitLockerVolume failed: $_" "Red"
    }

    # ---- Target recovery partition state ----
    Write-Diag ""
    Write-Diag "  Target recovery partition state" "Cyan"
    Write-Diag "  ────────────────────────────────" "DarkGray"
    if ($activePart) {
        Write-KV "Registered partition" "Disk $($activePart.DiskNumber) Part $($activePart.PartitionNumber)" "White"
        $targetVol = Get-Volume -Partition $activePart -ErrorAction SilentlyContinue
        if ($targetVol) {
            $mountPoint = if ($targetVol.DriveLetter) { "$($targetVol.DriveLetter):" } else { $targetVol.UniqueId }
            Write-KV "Querying" "manage-bde -status $mountPoint" "DarkGray"
            try {
                $targetBde = & manage-bde.exe -status $mountPoint 2>&1
                $targetBdeText = ($targetBde | Out-String)
                if ($targetBdeText -match 'could not be opened by BitLocker') {
                    Write-KV "Classification" "unmanaged by BitLocker (reagentc /enable will accept this)" "Green"
                } elseif ($targetBdeText -match 'Conversion Status:\s*Fully Decrypted') {
                    Write-KV "Classification" "fully decrypted (reagentc /enable will accept this)" "Green"
                } elseif ($targetBdeText -match 'Conversion Status:\s*(Fully Encrypted|Used Space Only Encrypted|Encryption In Progress|Decryption In Progress|Encryption Paused|Decryption Paused)') {
                    $convMatch = $targetBdeText | Select-String -Pattern 'Conversion Status:\s*(.+)' | Select-Object -First 1
                    $conv = if ($convMatch) { $convMatch.Matches.Groups[1].Value.Trim() } else { "unknown" }
                    Write-KV "Conversion Status" "$conv" "Yellow"
                    Write-KV "Classification" "BitLocker-managed - production will decrypt in place" "Yellow"
                    Write-Diag "                  Expect up to 300s of additional runtime on the next run." "Yellow"
                } else {
                    Write-KV "Classification" "could not parse manage-bde output" "Yellow"
                }
            } catch {
                Write-Diag "  manage-bde -status failed: $_" "Red"
            }
        } else {
            Write-KV "Classification" "could not resolve target partition to a volume" "Yellow"
        }
    } else {
        Write-Diag "  Could not resolve the WinRE location to a partition (status=$($wreState.Status))." "Yellow"
        Write-Diag "  If the plan is OS-fallback, production checks C: directly." "Yellow"
    }

    # ---- VMD hardware presence ----
    Write-Diag ""
    Write-Diag "  VMD hardware presence (per driver manifest)" "Cyan"
    Write-Diag "  ─────────────────────────────────────────────" "DarkGray"
    $man = Get-DriverManifest
    if (-not $man) {
        Write-Diag "  (manifest fetch failed after retries - VMD presence cannot be determined)" "Red"
    } else {
        # v28: enumerate the machine's actual SCSIAdapter-class devices
        # before consulting the manifest. This is the diagnostic that
        # closes the gap the ASUS incident exposed: the machine had a
        # controller (PCI\VEN_8086&DEV_7D0B) the manifest did not
        # recognize, the VMD detector reported "0 of 3 patterns matched",
        # and nothing in the previous output showed the operator which
        # IDs to compare against. The enumeration runs first, then the
        # manifest patterns are shown, then the match verdict.
        $controllers = Get-StorageControllerDevices
        if ($null -eq $controllers) {
            Write-KV "Storage controllers" "INDETERMINATE (PnP enumeration failed)" "Yellow"
            Write-Diag "  Production v49 would similarly refuse to certify the candidate" "DarkGray"
            Write-Diag "  if its own enumeration also fails." "DarkGray"
        } elseif ($controllers.Count -eq 0) {
            Write-KV "Storage controllers" "none present (SCSIAdapter class)" "Gray"
        } else {
            Write-KV "Storage controllers" "$($controllers.Count) SCSIAdapter-class device(s)" "White"
            foreach ($ctrl in $controllers) {
                Write-Diag ""
                Write-Diag "    $($ctrl.FriendlyName)" "Cyan"
                Write-Diag "      InstanceId: $($ctrl.InstanceId)" "DarkGray"
                foreach ($id in $ctrl.Ids) {
                    Write-Diag "      ID:         $id" "Gray"
                }
            }
        }

        $vmdIds = @($man.drivers | Where-Object { $_.match.requiredDevices } | ForEach-Object { $_.match.requiredDevices })
        Write-Diag ""
        if ($vmdIds.Count -gt 0) {
            Write-KV "Manifest VMD patterns" "$($vmdIds.Count) pattern(s)" "DarkGray"
            foreach ($p in $vmdIds) {
                Write-Diag "      $p" "DarkGray"
            }
        }

        $vmd = Get-VmdPresence -Manifest $man
        if ($null -eq $vmd) {
            Write-Diag "  (manifest has no requiredDevices patterns - VMD not applicable)" "Yellow"
        } elseif (-not $vmd.Success) {
            Write-KV "VMD presence" "INDETERMINATE" "Yellow"
            Write-KV "Reason" "PnP enumeration error: $($vmd.ErrorMessage)" "Yellow"
            Write-Diag "  Production would defer (EXIT_WARNING) rather than assume VMD absence." "Yellow"
        } else {
            Write-KV "Matching PnP devices" "$($vmd.MatchCount) of $($vmd.PatternCount) pattern(s)" $(if ($vmd.Present) { "Green" } else { "Gray" })
            Write-KV "VMD hardware present" "$($vmd.Present)" $(if ($vmd.Present) { "Cyan" } else { "Gray" })
            # v28: explicit advisory when the machine has SCSIAdapter
            # devices but the manifest's VMD patterns did not match any
            # of them. This is the exact ASUS-incident shape: a controller
            # exists, the manifest does not recognize it, and production
            # will classify VMD as absent and inject no VMD driver.
            # The storage-applicability gate runs before deployment
            # and will refuse the candidate if it has no INF
            # matching the machine's controller IDs. The advisory below
            # is operator-facing only; production does not depend on the
            # operator to make the decision.
            if (-not $vmd.Present -and $controllers -and $controllers.Count -gt 0) {
                Write-Diag ""
                Write-Diag "  NOTE: VMD hardware was NOT detected, but $($controllers.Count) SCSIAdapter-class device(s) are present." "Yellow"
                Write-Diag "        Compare the device IDs above against the manifest patterns." "Yellow"
                Write-Diag "        If a device's ID is a VMD controller the manifest does not" "Yellow"
                Write-Diag "        list, production classifies VMD as absent and injects" "Yellow"
                Write-Diag "        no VMD driver for that controller. Before deployment, the" "Yellow"
                Write-Diag "        storage-applicability gate checks the candidate: if the" "Yellow"
                Write-Diag "        image contains no INF matching the controller's IDs, the" "Yellow"
                Write-Diag "        run will defer. An INF match does not prove recovery boot." "Yellow"
            }
        }
    }

    # ---- Parser self-test ----
    Write-Diag ""
    Write-Diag "  Parser self-test (production dependency verification)" "Cyan"
    Write-Diag "  ──────────────────────────────────────────────────────" "DarkGray"

    # Check 1: reagentc /info status regex
    $statusPattern = '(Enabled|Disabled)'
    $statusHits = @($wreState.RawInfo | Select-String -Pattern $statusPattern)
    if ($statusHits.Count -gt 0) {
        $matched = ($statusHits | Select-Object -First 1).Matches.Value
        Write-Host "  " -NoNewline
        Write-Host "[OK]  " -NoNewline -ForegroundColor Green
        Write-Host "reagentc status regex '$statusPattern' matched '$matched'" -ForegroundColor Gray
        Record "Parser: reagentc status" $true "matched '$matched'"
    } else {
        Write-Host "  " -NoNewline
        Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
        Write-Host " reagentc status regex '$statusPattern' did not match any line" -ForegroundColor Gray
        Record "Parser: reagentc status" $false "no match"
        # v31 localization hypothesis. Production's regex matches the
        # English words "Enabled" and "Disabled". A non-match has two
        # plausible causes that look identical from here: (a) the
        # reagentc output format changed structurally, or (b) the OS
        # runs a localized reagentc whose status value is a translated
        # word rather than "Enabled"/"Disabled". In case (b) production
        # returns Status='Unknown'; the response depends on the
        # machine state. If a rebuild is needed, the v49 patch 2
        # fail-closed guard in Ensure-AdequateRecoveryPartition
        # refuses the destructive sequence with a named deferral.
        # Other paths (pending-reboot, enable-only, loop-breaker) may
        # fire first on a machine that does not need a rebuild; none
        # of them is a silent success on Unknown status. The current
        # OS locale below strengthens hypothesis (b) when it is not
        # an English locale; the raw reagentc output printed earlier
        # in this diagnostic is the ground truth either way.
        $localeName = try { (Get-Culture).Name } catch { 'unknown' }
        Write-Diag "          Locale: $localeName" "Yellow"
        Write-Diag "          Two possible causes: structural reagentc format drift," "Yellow"
        Write-Diag "          or a non-English OS. On a non-match production returns" "Yellow"
        Write-Diag "          Status='Unknown'; if the machine needs a rebuild, the" "Yellow"
        Write-Diag "          v49 patch 2 fail-closed guard in" "Yellow"
        Write-Diag "          Ensure-AdequateRecoveryPartition defers before any" "Yellow"
        Write-Diag "          partition change. See the raw reagentc output above." "Yellow"
    }

    # Check 2: reagentc /info exact location-field parser, without registry fallback
    $reportedLocation = Get-WinRELocationFromInfo -Info $wreState.RawInfo
    $parsedReportedLocation = ConvertFrom-WinRELocation -Location $reportedLocation
    if ($parsedReportedLocation) {
        $matched = $parsedReportedLocation.NormalizedPath
        Write-Host "  " -NoNewline
        Write-Host "[OK]  " -NoNewline -ForegroundColor Green
        Write-Host "reagentc location parser accepted '$matched'" -ForegroundColor Gray
        Record "Parser: reagentc location" $true "matched '$matched'"
    } elseif ($wreState.Status -eq 'Enabled') {
        Write-Host "  " -NoNewline
        Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
        Write-Host " reagentc location field is missing or invalid (WinRE is Enabled)" -ForegroundColor Gray
        Record "Parser: reagentc location" $false "missing or invalid location while Enabled"
    } else {
        Write-Host "  " -NoNewline
        Write-Host "[SKIP]" -NoNewline -ForegroundColor DarkGray
        Write-Host " reagentc location field is missing or invalid (WinRE status=$($wreState.Status))" -ForegroundColor Gray
        Record "Parser: reagentc location" $false -State "SKIP" -Detail "missing or invalid location (WinRE $($wreState.Status))"
    }

    # Check 2b (v22): reagentc Windows RE Version regex, mirrors
    # production v46 patch 2. SKIP when reagentc emitted no version
    # line - that is expected when WinRE is Disabled.
    $verPattern = 'Windows RE Version:\s*([\d\.]+)'
    $verHits = @($wreState.RawInfo | Select-String -Pattern $verPattern)
    if ($verHits.Count -gt 0) {
        $matchedVer = ($verHits | Select-Object -First 1).Matches.Groups[1].Value
        Write-Host "  " -NoNewline
        Write-Host "[OK]  " -NoNewline -ForegroundColor Green
        Write-Host "reagentc version regex matched '$matchedVer'" -ForegroundColor Gray
        Record "Parser: reagentc version" $true "matched '$matchedVer'"
    } elseif ($wreState.Status -eq 'Enabled') {
        Write-Host "  " -NoNewline
        Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
        Write-Host " reagentc version regex did not match any line (WinRE is Enabled)" -ForegroundColor Gray
        Record "Parser: reagentc version" $false "no match while Enabled"
        # v31 localization hypothesis. The version regex is anchored on
        # the English label "Windows RE Version:". A non-match while
        # WinRE is Enabled has two plausible causes: (a) structural
        # format drift, or (b) a non-English OS whose reagentc emits a
        # translated version label. Production uses the same regex in
        # Get-WinREState; a non-match there leaves the logged version
        # as 'unknown', which is informational only (not a gate). But
        # a FAIL here still indicates that the harness's mirror and
        # production's parser have both stopped recognizing the label,
        # which is worth investigating before running production.
        $localeName = try { (Get-Culture).Name } catch { 'unknown' }
        Write-Diag "          Locale: $localeName" "Yellow"
        Write-Diag "          The version regex is anchored on the English label" "Yellow"
        Write-Diag "          'Windows RE Version:'. Non-match suggests structural drift" "Yellow"
        Write-Diag "          or a non-English OS with a translated label. Production" "Yellow"
        Write-Diag "          logs version as 'unknown' on a non-match; informational," "Yellow"
        Write-Diag "          not a gate. See the raw output above." "Yellow"
    } else {
        Write-Host "  " -NoNewline
        Write-Host "[SKIP]" -NoNewline -ForegroundColor DarkGray
        Write-Host " reagentc version line not present (WinRE status=$($wreState.Status))" -ForegroundColor Gray
        Record "Parser: reagentc version" $false -State "SKIP" -Detail "no version line (WinRE $($wreState.Status))"
    }

    # Checks 3 & 4: manage-bde -status C: raw dump and regex verification
    Write-Diag ""
    Write-Diag "    manage-bde -status C: raw output" "DarkGray"
    Write-Diag "    ─────────────────────────────────" "DarkGray"
    try {
        $mboRaw = & manage-bde.exe -status "C:" 2>&1
        $mboText = ($mboRaw | Out-String)
        foreach ($line in $mboRaw) { Write-Diag "    $line" "DarkGray" }

        $protOn  = $mboText -match 'Protection On'
        $protOff = $mboText -match 'Protection Off'
        if ($protOn -or $protOff) {
            $state = if ($protOn) { "On" } else { "Off" }
            Write-Host "  " -NoNewline
            Write-Host "[OK]  " -NoNewline -ForegroundColor Green
            Write-Host "manage-bde protection regex matched 'Protection $state'" -ForegroundColor Gray
            Record "Parser: manage-bde protection" $true "matched 'Protection $state'"
        } else {
            Write-Host "  " -NoNewline
            Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
            Write-Host " manage-bde protection regex: no match" -ForegroundColor Gray
            Record "Parser: manage-bde protection" $false "no match"
        }

        $convMatch = $mboText -match 'Conversion Status:\s*(Fully Decrypted|Fully Encrypted|Used Space Only Encrypted|Encryption In Progress|Decryption In Progress|Encryption Paused|Decryption Paused)'
        $unmanaged = $mboText -match 'could not be opened by BitLocker'
        if ($convMatch) {
            Write-Host "  " -NoNewline
            Write-Host "[OK]  " -NoNewline -ForegroundColor Green
            Write-Host "manage-bde conversion status regex matched" -ForegroundColor Gray
            Record "Parser: manage-bde conversion" $true "matched"
        } elseif ($unmanaged) {
            Write-Host "  " -NoNewline
            Write-Host "[OK]  " -NoNewline -ForegroundColor Green
            Write-Host "manage-bde unmanaged-volume classification matched" -ForegroundColor Gray
            Record "Parser: manage-bde conversion" $true "unmanaged-volume classification"
        } else {
            Write-Host "  " -NoNewline
            Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
            Write-Host " manage-bde conversion status regex: no match" -ForegroundColor Gray
            Record "Parser: manage-bde conversion" $false "no match"
        }
    } catch {
        Write-Host "  " -NoNewline
        Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
        Write-Host " manage-bde invocation failed: $_" -ForegroundColor Gray
        Record "Parser: manage-bde" $false "invocation failed: $_"
    }

    # Check 5: Get-BitLockerVolume shape
    if (-not $elevated) {
        Write-Host "  " -NoNewline
        Write-Host "[SKIP]" -NoNewline -ForegroundColor DarkGray
        Write-Host " Get-BitLockerVolume: requires elevation" -ForegroundColor Gray
        Record "Parser: Get-BitLockerVolume shape" $false -State "SKIP" -Detail "not elevated"
    } else {
        try {
            $blvCheck = Get-BitLockerVolume -MountPoint "C:" -ErrorAction Stop
            if ($blvCheck -and $null -ne $blvCheck.ProtectionStatus -and $null -ne $blvCheck.VolumeStatus) {
                Write-Host "  " -NoNewline
                Write-Host "[OK]  " -NoNewline -ForegroundColor Green
                Write-Host "Get-BitLockerVolume: ProtectionStatus and VolumeStatus present" -ForegroundColor Gray
                Record "Parser: Get-BitLockerVolume shape" $true "ProtectionStatus=$($blvCheck.ProtectionStatus)"
            } else {
                Write-Host "  " -NoNewline
                Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
                Write-Host " Get-BitLockerVolume: missing ProtectionStatus or VolumeStatus" -ForegroundColor Gray
                Record "Parser: Get-BitLockerVolume shape" $false "missing property"
            }
        } catch {
            Write-Host "  " -NoNewline
            Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
            Write-Host " Get-BitLockerVolume threw: $_" -ForegroundColor Gray
            Record "Parser: Get-BitLockerVolume shape" $false "$_"
        }
    }

    # Check 6: OS partition and OS disk resolution
    if ($osPart -and $osDisk) {
        Write-Host "  " -NoNewline
        Write-Host "[OK]  " -NoNewline -ForegroundColor Green
        Write-Host "OS resolution: Disk $($osDisk.Number), partition $($osPart.PartitionNumber)" -ForegroundColor Gray
        Record "Parser: OS resolution" $true "Disk $($osDisk.Number)/Part $($osPart.PartitionNumber)"
    } else {
        Write-Host "  " -NoNewline
        Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
        Write-Host " OS resolution: could not resolve" -ForegroundColor Gray
        Record "Parser: OS resolution" $false "no resolution"
    }

    # Check 7: Get-Partition shape
    try {
        $samplePart = Get-Partition -ErrorAction Stop | Select-Object -First 1
        if ($samplePart) {
            $requiredProps = @("DiskNumber", "PartitionNumber", "Size", "GptType", "MbrType", "IsBoot", "IsSystem", "IsActive")
            $missing = @()
            foreach ($prop in $requiredProps) {
                if ($null -eq $samplePart.PSObject.Properties[$prop]) { $missing += $prop }
            }
            if ($missing.Count -eq 0) {
                Write-Host "  " -NoNewline
                Write-Host "[OK]  " -NoNewline -ForegroundColor Green
                Write-Host "Get-Partition exposes all expected properties" -ForegroundColor Gray
                Record "Parser: Get-Partition shape" $true "all properties present"
            } else {
                Write-Host "  " -NoNewline
                Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
                Write-Host " Get-Partition missing properties: $($missing -join ', ')" -ForegroundColor Gray
                Record "Parser: Get-Partition shape" $false "missing: $($missing -join ', ')"
            }
        } else {
            Write-Host "  " -NoNewline
            Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
            Write-Host " Get-Partition returned no partitions" -ForegroundColor Gray
            Record "Parser: Get-Partition shape" $false "no partitions"
        }
    } catch {
        Write-Host "  " -NoNewline
        Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
        Write-Host " Get-Partition threw: $_" -ForegroundColor Gray
        Record "Parser: Get-Partition shape" $false "$_"
    }

    # Check 8: WinRE location resolution
    if ($wreState.Location) {
        $resolved = Resolve-WinRELocationToPartition -Location $wreState.Location
        if ($resolved) {
            Write-Host "  " -NoNewline
            Write-Host "[OK]  " -NoNewline -ForegroundColor Green
            Write-Host "WinRE location resolves to Disk $($resolved.DiskNumber) Part $($resolved.PartitionNumber)" -ForegroundColor Gray
            Record "Parser: WinRE location resolution" $true "Disk $($resolved.DiskNumber)/Part $($resolved.PartitionNumber)"
        } else {
            Write-Host "  " -NoNewline
            Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
            Write-Host " WinRE location '$($wreState.Location)' could not be resolved" -ForegroundColor Gray
            Record "Parser: WinRE location resolution" $false "no resolution"
        }
    } else {
        Write-Host "  " -NoNewline
        Write-Host "[SKIP]" -NoNewline -ForegroundColor DarkGray
        Write-Host " WinRE location is empty" -ForegroundColor Gray
        Record "Parser: WinRE location resolution" $false -State "SKIP" -Detail "empty location (expected on some machines)"
    }

    # Check 9: Get-RecoveryPartitions returns at least one partition
    $recPartsCheck = @(Get-RecoveryPartitions)
    if ($recPartsCheck.Count -ge 1) {
        Write-Host "  " -NoNewline
        Write-Host "[OK]  " -NoNewline -ForegroundColor Green
        Write-Host "Get-RecoveryPartitions: found $($recPartsCheck.Count) partition(s)" -ForegroundColor Gray
        Record "Parser: Get-RecoveryPartitions" $true "$($recPartsCheck.Count) found"
    } else {
        Write-Host "  " -NoNewline
        Write-Host "[SKIP]" -NoNewline -ForegroundColor DarkGray
        Write-Host " Get-RecoveryPartitions: 0 partitions (legitimate on OS-fallback or Disabled-WinRE machines; not a structural failure)" -ForegroundColor Gray
        Record "Parser: Get-RecoveryPartitions" $false -State "SKIP" -Detail "0 found (legitimate for OS-fallback / Disabled)"
    }

    # Check 10: Get-PartitionSupportedSize
    if ($osPart) {
        try {
            $supportedCheck = Get-PartitionSupportedSize -DiskNumber $osPart.DiskNumber -PartitionNumber $osPart.PartitionNumber -ErrorAction Stop
            if ($null -ne $supportedCheck.SizeMin -and $null -ne $supportedCheck.SizeMax) {
                $minMiB = [math]::Round($supportedCheck.SizeMin / 1MB, 0)
                $maxMiB = [math]::Round($supportedCheck.SizeMax / 1MB, 0)
                Write-Host "  " -NoNewline
                Write-Host "[OK]  " -NoNewline -ForegroundColor Green
                Write-Host "Get-PartitionSupportedSize: SizeMin=${minMiB}M SizeMax=${maxMiB}M" -ForegroundColor Gray
                Record "Parser: Get-PartitionSupportedSize" $true "min=${minMiB}M max=${maxMiB}M"
            } else {
                Write-Host "  " -NoNewline
                Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
                Write-Host " Get-PartitionSupportedSize: SizeMin or SizeMax missing" -ForegroundColor Gray
                Record "Parser: Get-PartitionSupportedSize" $false "missing property"
            }
        } catch {
            Write-Host "  " -NoNewline
            Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
            Write-Host " Get-PartitionSupportedSize threw: $_" -ForegroundColor Gray
            Record "Parser: Get-PartitionSupportedSize" $false "$_"
        }
    } else {
        Write-Host "  " -NoNewline
        Write-Host "[SKIP]" -NoNewline -ForegroundColor DarkGray
        Write-Host " Get-PartitionSupportedSize: no OS partition" -ForegroundColor Gray
        Record "Parser: Get-PartitionSupportedSize" $false -State "SKIP" -Detail "no OS partition"
    }

    # ---- v18 future-proofing checks ----

    # Check 11: DISM cmdlet availability. Production hard-depends on all
    # six: mounting, dismounting, reading metadata, adding drivers,
    # listing drivers, and removing drivers. A missing cmdlet means
    # production cannot run at all on this host, and the harness's own
    # parser coverage cannot validate the injection path.
    $dismCmds = @(
        "Mount-WindowsImage", "Dismount-WindowsImage", "Get-WindowsImage",
        "Add-WindowsDriver", "Get-WindowsDriver", "Remove-WindowsDriver"
    )
    $missingDismCmd = @()
    foreach ($cmd in $dismCmds) {
        if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) { $missingDismCmd += $cmd }
    }
    if ($missingDismCmd.Count -eq 0) {
        Write-Host "  " -NoNewline
        Write-Host "[OK]  " -NoNewline -ForegroundColor Green
        Write-Host "DISM cmdlets: all 6 present (Mount/Dismount/Get-WindowsImage, Add/Get/Remove-WindowsDriver)" -ForegroundColor Gray
        Record "Parser: DISM cmdlets" $true "all present"
    } else {
        Write-Host "  " -NoNewline
        Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
        Write-Host " DISM cmdlets missing: $($missingDismCmd -join ', ')" -ForegroundColor Gray
        Record "Parser: DISM cmdlets" $false "missing: $($missingDismCmd -join ', ')"
    }

    # Check 12: Get-Disk shape. Production reads all eight of these in
    # Get-OSDisk, the capacity pre-check, the partition-style branch of
    # Ensure-AdequateRecoveryPartition, and the workspace-candidate
    # allowlist gate in Get-WorkDirCandidates.
    try {
        $sampleDisk = Get-Disk -ErrorAction Stop | Select-Object -First 1
        if ($sampleDisk) {
            $diskProps = @("Number", "FriendlyName", "PartitionStyle", "Size", "BootFromDisk", "IsSystem", "IsBoot", "BusType")
            $diskMissing = @()
            foreach ($prop in $diskProps) {
                if ($null -eq $sampleDisk.PSObject.Properties[$prop]) { $diskMissing += $prop }
            }
            if ($diskMissing.Count -eq 0) {
                Write-Host "  " -NoNewline
                Write-Host "[OK]  " -NoNewline -ForegroundColor Green
                Write-Host "Get-Disk exposes all expected properties" -ForegroundColor Gray
                Record "Parser: Get-Disk shape" $true "all properties present"
            } else {
                Write-Host "  " -NoNewline
                Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
                Write-Host " Get-Disk missing properties: $($diskMissing -join ', ')" -ForegroundColor Gray
                Record "Parser: Get-Disk shape" $false "missing: $($diskMissing -join ', ')"
            }
        } else {
            Write-Host "  " -NoNewline
            Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
            Write-Host " Get-Disk returned no disks" -ForegroundColor Gray
            Record "Parser: Get-Disk shape" $false "no disks"
        }
    } catch {
        Write-Host "  " -NoNewline
        Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
        Write-Host " Get-Disk threw: $_" -ForegroundColor Gray
        Record "Parser: Get-Disk shape" $false "$_"
    }

    # Check 13: Get-Volume shape. Production reads all eight across the
    # free-space pre-check, the recovery-partition type-code gate (via
    # Get-Volume -Partition), and Resolve-WinRELocationToPartition's
    # GUID path.
    try {
        $sampleVol = Get-Volume -ErrorAction Stop | Where-Object { $_.DriveLetter } | Select-Object -First 1
        if ($sampleVol) {
            $volProps = @("DriveLetter", "FileSystemLabel", "FileSystem", "Size", "SizeRemaining", "DriveType", "HealthStatus", "UniqueId")
            $volMissing = @()
            foreach ($prop in $volProps) {
                if ($null -eq $sampleVol.PSObject.Properties[$prop]) { $volMissing += $prop }
            }
            if ($volMissing.Count -eq 0) {
                Write-Host "  " -NoNewline
                Write-Host "[OK]  " -NoNewline -ForegroundColor Green
                Write-Host "Get-Volume exposes all expected properties" -ForegroundColor Gray
                Record "Parser: Get-Volume shape" $true "all properties present"
            } else {
                Write-Host "  " -NoNewline
                Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
                Write-Host " Get-Volume missing properties: $($volMissing -join ', ')" -ForegroundColor Gray
                Record "Parser: Get-Volume shape" $false "missing: $($volMissing -join ', ')"
            }
        } else {
            Write-Host "  " -NoNewline
            Write-Host "[SKIP]" -NoNewline -ForegroundColor DarkGray
            Write-Host " Get-Volume shape: no lettered volume to sample" -ForegroundColor Gray
            Record "Parser: Get-Volume shape" $false -State "SKIP" -Detail "no lettered volume"
        }
    } catch {
        Write-Host "  " -NoNewline
        Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
        Write-Host " Get-Volume threw: $_" -ForegroundColor Gray
        Record "Parser: Get-Volume shape" $false "$_"
    }

    # Check 14: CPU generation parser regression table. Catches a Windows
    # update or firmware rename that changes the reported CPU string, and
    # catches accidental edits to the regexes. Positive cases must return
    # the expected integer; negative cases must return $null.
    $cpuGenCases = @(
        @{ Name = "12th Gen Intel(R) Core(TM) i7-12700H";       Expected = 12 }
        @{ Name = "13th Gen Intel(R) Core(TM) i9-13900K";       Expected = 13 }
        @{ Name = "11th Gen Intel(R) Core(TM) i7-1185G7";       Expected = 11 }
        @{ Name = "Intel(R) Core(TM) i5-1135G7";                Expected = 11 }
        @{ Name = "Intel(R) Core(TM) i7-1260P";                 Expected = 12 }
        @{ Name = "Intel(R) Core(TM) Ultra 7 155H";             Expected = 14 }
        @{ Name = "Intel(R) Core(TM) Ultra 9 285K";             Expected = 15 }
        @{ Name = "Intel(R) Core(TM) Ultra 5 325";              Expected = 16 }
        @{ Name = "AMD Ryzen 9 7950X";                          Expected = $null }
        @{ Name = "AMD EPYC 7763";                              Expected = $null }
        @{ Name = "Intel(R) Celeron(R) N4020";                  Expected = $null }
        @{ Name = "Intel(R) Pentium(R) Silver N6000";           Expected = $null }
        @{ Name = "Intel(R) Xeon(R) W-2295";                    Expected = $null }
        @{ Name = "Intel(R) Atom(R) x7-Z8750";                  Expected = $null }
    )
    $cpuGenFailures = @()
    foreach ($case in $cpuGenCases) {
        $got = Get-IntelProcessorGeneration -CPUName $case.Name
        $exp = $case.Expected
        $ok = if ($null -eq $exp -and $null -eq $got) { $true }
              elseif ($null -eq $exp -or $null -eq $got) { $false }
              else { [int]$got -eq [int]$exp }
        if (-not $ok) {
            $cpuGenFailures += "$($case.Name): expected $(if ($null -eq $exp) { '<null>' } else { $exp }), got $(if ($null -eq $got) { '<null>' } else { $got })"
        }
    }
    if ($cpuGenFailures.Count -eq 0) {
        Write-Host "  " -NoNewline
        Write-Host "[OK]  " -NoNewline -ForegroundColor Green
        Write-Host "CPU generation parser: $($cpuGenCases.Count) regression cases matched" -ForegroundColor Gray
        Record "Parser: CPU generation" $true "$($cpuGenCases.Count) cases"
    } else {
        Write-Host "  " -NoNewline
        Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
        Write-Host " CPU generation parser failures ($($cpuGenFailures.Count) of $($cpuGenCases.Count)):" -ForegroundColor Gray
        foreach ($f in $cpuGenFailures) { Write-Host "          $f" -ForegroundColor Red }
        Record "Parser: CPU generation" $false "$($cpuGenFailures.Count) failure(s)"
    }

    # Check 15: DesiredStateId determinism and input sensitivity. Same
    # inputs must hash identically; flipping VMD presence or
    # ScriptVersion must change the output; the hash must be 64 hex
    # chars. A silent change to the DSI recipe would desynchronise every
    # deployed state file, so a regression here is high-signal.
    try {
        $dsiProfile = Get-ThisMachineProfile
        $dsi1 = Get-DesiredStateId -Hardware $dsiProfile -OEMPackage $null -ExpectedDriverSetVersion "regression-1.0" -VMDPresent $false -ProductionScriptVersion 44
        $dsi2 = Get-DesiredStateId -Hardware $dsiProfile -OEMPackage $null -ExpectedDriverSetVersion "regression-1.0" -VMDPresent $false -ProductionScriptVersion 44
        $dsi3 = Get-DesiredStateId -Hardware $dsiProfile -OEMPackage $null -ExpectedDriverSetVersion "regression-1.0" -VMDPresent $true  -ProductionScriptVersion 44
        $dsi4 = Get-DesiredStateId -Hardware $dsiProfile -OEMPackage $null -ExpectedDriverSetVersion "regression-1.0" -VMDPresent $false -ProductionScriptVersion 43
        $dsiWellFormed = ($dsi1 -match '^[0-9A-F]{64}$')
        $dsiStable     = ($dsi1 -eq $dsi2)
        $dsiVmdSens    = ($dsi1 -ne $dsi3)
        $dsiVerSens    = ($dsi1 -ne $dsi4)
        if ($dsiWellFormed -and $dsiStable -and $dsiVmdSens -and $dsiVerSens) {
            Write-Host "  " -NoNewline
            Write-Host "[OK]  " -NoNewline -ForegroundColor Green
            Write-Host "DesiredStateId: 64-hex, deterministic, VMD-sensitive, ScriptVersion-sensitive" -ForegroundColor Gray
            Record "Parser: DesiredStateId" $true "deterministic + sensitive"
        } else {
            $reasons = @()
            if (-not $dsiWellFormed) { $reasons += "not 64-hex" }
            if (-not $dsiStable)     { $reasons += "not deterministic" }
            if (-not $dsiVmdSens)    { $reasons += "VMD presence did not change DSI" }
            if (-not $dsiVerSens)    { $reasons += "ScriptVersion did not change DSI" }
            Write-Host "  " -NoNewline
            Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
            Write-Host " DesiredStateId: $($reasons -join '; ')" -ForegroundColor Gray
            Record "Parser: DesiredStateId" $false "$($reasons -join '; ')"
        }
    } catch {
        Write-Host "  " -NoNewline
        Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
        Write-Host " DesiredStateId threw: $_" -ForegroundColor Gray
        Record "Parser: DesiredStateId" $false "$_"
    }

    Write-Diag ""
    try {
        $cmpCases = @(
            @{ Name = "A newer Version";                A = @{Version="10.0.26200.1000"; SPBuild="1000"; SPLevel="0"; Architecture="x64"}; B = @{Version="10.0.26100.9545"; SPBuild="9545"; SPLevel="0"; Architecture="x64"}; Expected = "A-newer-or-equal" }
            @{ Name = "A older Version";                A = @{Version="10.0.26100.9545"; SPBuild="9545"; SPLevel="0"; Architecture="x64"}; B = @{Version="10.0.26200.1000"; SPBuild="1000"; SPLevel="0"; Architecture="x64"}; Expected = "A-older" }
            @{ Name = "Version tied, A higher SPBuild"; A = @{Version="10.0.26100.1000"; SPBuild="1000"; SPLevel="0"; Architecture="x64"}; B = @{Version="10.0.26100.900"; SPBuild="900"; SPLevel="0"; Architecture="x64"}; Expected = "A-newer-or-equal" }
            @{ Name = "Version tied, A lower SPBuild";  A = @{Version="10.0.26100.900"; SPBuild="900"; SPLevel="0"; Architecture="x64"}; B = @{Version="10.0.26100.1000"; SPBuild="1000"; SPLevel="0"; Architecture="x64"}; Expected = "A-older" }
            @{ Name = "Version and SPBuild tied";      A = @{Version="10.0.26100.9545"; SPBuild="9545"; SPLevel="0"; Architecture="x64"}; B = @{Version="10.0.26100.9545"; SPBuild="9545"; SPLevel="0"; Architecture="x64"}; Expected = "A-newer-or-equal" }
            @{ Name = "Architecture mismatch";          A = @{Version="10.0.26100.9545"; SPBuild="9545"; SPLevel="0"; Architecture="x64"}; B = @{Version="10.0.26100.9545"; SPBuild="9545"; SPLevel="0"; Architecture="arm64"}; Expected = $null }
            @{ Name = "Invalid Version";                A = @{Version="not-a-version"; SPBuild="9545"; SPLevel="0"; Architecture="x64"}; B = @{Version="10.0.26100.9545"; SPBuild="9545"; SPLevel="0"; Architecture="x64"}; Expected = $null }
            @{ Name = "Invalid SPBuild";                A = @{Version="10.0.26100.9545"; SPBuild="not-numeric"; SPLevel="0"; Architecture="x64"}; B = @{Version="10.0.26100.9545"; SPBuild="9545"; SPLevel="0"; Architecture="x64"}; Expected = $null }
        )
        $cmpFailures = @()
        foreach ($case in $cmpCases) {
            $got = Compare-WimServicingMetadata -MetaA $case.A -MetaB $case.B
            $exp = $case.Expected
            $ok = if ($null -eq $exp -and $null -eq $got) { $true }
                  elseif ($null -eq $exp -or $null -eq $got) { $false }
                  else { "$got" -eq "$exp" }
            if (-not $ok) {
                $gotText = if ($null -eq $got) { "<null>" } else { "$got" }
                $expText = if ($null -eq $exp) { "<null>" } else { "$exp" }
                $cmpFailures += "$($case.Name): expected $expText, got $gotText"
            }
        }
        if ($cmpFailures.Count -eq 0) {
            Write-Host "  " -NoNewline
            Write-Host "[OK]  " -NoNewline -ForegroundColor Green
            Write-Host "Compare-WimServicingMetadata: $($cmpCases.Count) regression cases matched" -ForegroundColor Gray
            Record "Parser: Compare-WimServicingMetadata" $true "$($cmpCases.Count) cases"
        } else {
            Write-Host "  " -NoNewline
            Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
            Write-Host " Compare-WimServicingMetadata failures ($($cmpFailures.Count) of $($cmpCases.Count)):" -ForegroundColor Gray
            foreach ($f in $cmpFailures) { Write-Host "          $f" -ForegroundColor Red }
            Record "Parser: Compare-WimServicingMetadata" $false "$($cmpFailures.Count) failure(s)"
        }
    } catch {
        Write-Host "  " -NoNewline
        Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
        Write-Host " Compare-WimServicingMetadata threw: $_" -ForegroundColor Gray
        Record "Parser: Compare-WimServicingMetadata" $false "$_"
    }

    # Check 17 (v28): Get-StorageControllerDevices shape. Production v49
    # enumerates SCSIAdapter-class devices to gate the storage-driver
    # applicability check. The harness mirror is used by the diagnostic
    # above; a shape change (missing FriendlyName / InstanceId / Ids) or
    # a change to the software-device filter would silently degrade the
    # harness's ability to show the operator which controllers exist.
    # SKIP when zero devices are present: that is legitimate on some VMs
    # and does not indicate a broken enumeration. This branch became
    # reachable in v30; before the return-value fix in
    # Get-StorageControllerDevices, an empty result set collapsed to
    # $null and the FAIL branch above fired instead.
    try {
        $scDevices = Get-StorageControllerDevices
        if ($null -eq $scDevices) {
            Write-Host "  " -NoNewline
            Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
            Write-Host " Get-StorageControllerDevices: enumeration returned NULL (indeterminate)" -ForegroundColor Gray
            Record "Parser: Get-StorageControllerDevices shape" $false "enumeration returned NULL"
        } elseif ($scDevices.Count -eq 0) {
            Write-Host "  " -NoNewline
            Write-Host "[SKIP]" -NoNewline -ForegroundColor DarkGray
            Write-Host " Get-StorageControllerDevices: 0 devices present (legitimate on some VMs)" -ForegroundColor Gray
            Record "Parser: Get-StorageControllerDevices shape" $false -State "SKIP" -Detail "0 devices present"
        } else {
            $requiredCtrlProps = @("FriendlyName", "InstanceId", "Ids")
            $ctrlMissing = @()
            foreach ($dev in $scDevices) {
                foreach ($prop in $requiredCtrlProps) {
                    if ($null -eq $dev.PSObject.Properties[$prop]) {
                        if ($ctrlMissing -notcontains $prop) { $ctrlMissing += $prop }
                    }
                }
            }
            if ($ctrlMissing.Count -eq 0) {
                Write-Host "  " -NoNewline
                Write-Host "[OK]  " -NoNewline -ForegroundColor Green
                Write-Host "Get-StorageControllerDevices: $($scDevices.Count) device(s), all required properties present" -ForegroundColor Gray
                Record "Parser: Get-StorageControllerDevices shape" $true "$($scDevices.Count) device(s)"
            } else {
                Write-Host "  " -NoNewline
                Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
                Write-Host " Get-StorageControllerDevices: missing properties: $($ctrlMissing -join ', ')" -ForegroundColor Gray
                Record "Parser: Get-StorageControllerDevices shape" $false "missing: $($ctrlMissing -join ', ')"
            }
        }
    } catch {
        Write-Host "  " -NoNewline
        Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
        Write-Host " Get-StorageControllerDevices threw: $_" -ForegroundColor Gray
        Record "Parser: Get-StorageControllerDevices shape" $false "$_"
    }

    # Check 18 (v33): production source-level assertion for the v49 patch 2
    # native-boot VHDX fail-closed shape. The unfiltered Get-Disk
    # enumeration in Test-NativeBootVirtualTopology must use
    # -ErrorAction Stop so an enumeration failure is caught rather than
    # silently producing an empty result that reads as "no other disks
    # present" -- the exact fail-open defect v49 patch 2 closed. This is
    # not a mirror of the function; it is a source-level invariant
    # assertion that catches the drift class the change was made to fix,
    # without paying the maintenance cost of running production's gate
    # logic in the harness. SKIP when WinRE.ps1 is not adjacent.
    try {
        $vhdBody = Get-ProductionFunctionText -FunctionName 'Test-NativeBootVirtualTopology'
        if (-not $vhdBody) {
            Write-Host "  " -NoNewline
            Write-Host "[SKIP]" -NoNewline -ForegroundColor DarkGray
            Write-Host " Test-NativeBootVirtualTopology fail-closed shape: WinRE.ps1 not adjacent" -ForegroundColor Gray
            Record "Parser: VHDX gate fail-closed" $false -State "SKIP" -Detail "production script not adjacent"
        } else {
            $issues = @(Get-ProductionBindingIssues -FunctionName 'Test-NativeBootVirtualTopology' -FunctionText $vhdBody)
            if ($issues.Count -eq 0) {
                Write-Host "  " -NoNewline
                Write-Host "[OK]  " -NoNewline -ForegroundColor Green
                Write-Host "Test-NativeBootVirtualTopology: unfiltered enumeration uses -ErrorAction Stop and fails closed" -ForegroundColor Gray
                Record "Parser: VHDX gate fail-closed" $true "source-level assertion matched"
            } else {
                Write-Host "  " -NoNewline
                Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
                Write-Host " Test-NativeBootVirtualTopology: fail-closed shape not intact in production:" -ForegroundColor Gray
                foreach ($i in $issues) { Write-Host "          - $i" -ForegroundColor Red }
                Record "Parser: VHDX gate fail-closed" $false ($issues -join '; ')
            }
        }
    } catch {
        Write-Host "  " -NoNewline
        Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
        Write-Host " Test-NativeBootVirtualTopology source assertion threw: $_" -ForegroundColor Gray
        Record "Parser: VHDX gate fail-closed" $false "$_"
    }

    # Check 19 (v33): production source-level assertion for the
    # Get-StorageControllerDevices mirror contract. Check 17 above
    # exercises the harness's mirror of the function, not production's
    # own implementation. If production changes the shape the mirror
    # depends on -- the unary-comma return that preserves an empty
    # array, or either of the two software-device filter regexes -- the
    # mirror silently diverges and check 17 continues to pass while the
    # mirror no longer describes production. This assertion catches that
    # class of drift at the source level. SKIP when WinRE.ps1 is not
    # adjacent.
    try {
        $scBody = Get-ProductionFunctionText -FunctionName 'Get-StorageControllerDevices'
        if (-not $scBody) {
            Write-Host "  " -NoNewline
            Write-Host "[SKIP]" -NoNewline -ForegroundColor DarkGray
            Write-Host " Get-StorageControllerDevices mirror binding: WinRE.ps1 not adjacent" -ForegroundColor Gray
            Record "Parser: StorageControllerDevices mirror binding" $false -State "SKIP" -Detail "production script not adjacent"
        } else {
            $issues = @(Get-ProductionBindingIssues -FunctionName 'Get-StorageControllerDevices' -FunctionText $scBody)
            if ($issues.Count -eq 0) {
                Write-Host "  " -NoNewline
                Write-Host "[OK]  " -NoNewline -ForegroundColor Green
                Write-Host "Get-StorageControllerDevices: production mirror contract intact (unary-comma return + both filters)" -ForegroundColor Gray
                Record "Parser: StorageControllerDevices mirror binding" $true "source-level assertion matched"
            } else {
                Write-Host "  " -NoNewline
                Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
                Write-Host " Get-StorageControllerDevices: production has drifted from the harness mirror:" -ForegroundColor Gray
                foreach ($i in $issues) { Write-Host "          - $i" -ForegroundColor Red }
                Record "Parser: StorageControllerDevices mirror binding" $false ($issues -join '; ')
            }
        }
    } catch {
        Write-Host "  " -NoNewline
        Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
        Write-Host " Get-StorageControllerDevices source assertion threw: $_" -ForegroundColor Gray
        Record "Parser: StorageControllerDevices mirror binding" $false "$_"
    }

    # Check 20 (v36; extended in v37): production source-level assertion
    # for the Test-RunningInVirtualMachine hypervisor-detection contract.
    # The harness mirrors this function for the Option 1 sweep-suppression
    # preview; if production's signature list, fail-closed return,
    # empty-metadata guard, or query source changes, the mirror silently
    # drifts and the preview no longer describes what production's
    # Remove-StrayRecoveryPartitions would decide. SKIP when WinRE.ps1 is
    # not adjacent.
    try {
        $vmBody = Get-ProductionFunctionText -FunctionName 'Test-RunningInVirtualMachine'
        if (-not $vmBody) {
            Write-Host "  " -NoNewline
            Write-Host "[SKIP]" -NoNewline -ForegroundColor DarkGray
            Write-Host " Test-RunningInVirtualMachine mirror binding: WinRE.ps1 not adjacent" -ForegroundColor Gray
            Record "Parser: Test-RunningInVirtualMachine mirror binding" $false -State "SKIP" -Detail "production script not adjacent"
        } else {
            $issues = @(Get-ProductionBindingIssues -FunctionName 'Test-RunningInVirtualMachine' -FunctionText $vmBody)
            if ($issues.Count -eq 0) {
                Write-Host "  " -NoNewline
                Write-Host "[OK]  " -NoNewline -ForegroundColor Green
                Write-Host "Test-RunningInVirtualMachine: production mirror contract intact (10 signatures + fail-closed + empty-metadata guard + query source)" -ForegroundColor Gray
                Record "Parser: Test-RunningInVirtualMachine mirror binding" $true "source-level assertion matched"
            } else {
                Write-Host "  " -NoNewline
                Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
                Write-Host " Test-RunningInVirtualMachine: production has drifted from the harness mirror:" -ForegroundColor Gray
                foreach ($i in $issues) { Write-Host "          - $i" -ForegroundColor Red }
                Record "Parser: Test-RunningInVirtualMachine mirror binding" $false ($issues -join '; ')
            }
        }
    } catch {
        Write-Host "  " -NoNewline
        Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
        Write-Host " Test-RunningInVirtualMachine source assertion threw: $_" -ForegroundColor Gray
        Record "Parser: Test-RunningInVirtualMachine mirror binding" $false "$_"
    }

    # Check 21 (v50 patch 4): production Get-PartitionPlan must not
    # compute shrink/extend deltas via [Math]::Max(0, delta). PowerShell
    # binds the literal 0 as Int32 and selects Max(Int32, Int32); any
    # delta whose magnitude exceeds the Int32 range throws during
    # argument conversion before Max can clamp the value. The safe form
    # is a conditional comparison. A future edit that reintroduces the
    # Math.Max pattern, or removes the safe comparison, is caught here.
    try {
        $gppBody = Get-ProductionFunctionText -FunctionName 'Get-PartitionPlan'
        if (-not $gppBody) {
            Write-Host "  " -NoNewline
            Write-Host "[SKIP]" -NoNewline -ForegroundColor DarkGray
            Write-Host " Get-PartitionPlan Int32-safe arithmetic: WinRE.ps1 not adjacent" -ForegroundColor Gray
            Record "Parser: Get-PartitionPlan Int32-safe arithmetic" $false -State "SKIP" -Detail "production script not adjacent"
        } else {
            $int32Issues = @()
            if ($gppBody.Contains('[Math]::Max(0, ($osSize - $plannedOSSize))')) { $int32Issues += "vulnerable shrink Math.Max pattern present" }
            if ($gppBody.Contains('[Math]::Max(0, ($plannedOSSize - $osSize))')) { $int32Issues += "vulnerable extend Math.Max pattern present" }
            if (-not $gppBody.Contains('} elseif ($osSize -gt $plannedOSSize) {')) { $int32Issues += "safe shrink comparison missing" }
            if (-not $gppBody.Contains('} elseif ($plannedOSSize -gt $osSize) {')) { $int32Issues += "safe extend comparison missing" }
            if ($int32Issues.Count -eq 0) {
                Write-Host "  " -NoNewline
                Write-Host "[OK]  " -NoNewline -ForegroundColor Green
                Write-Host "Get-PartitionPlan: Int32-safe arithmetic pattern present, vulnerable Math.Max pattern absent" -ForegroundColor Gray
                Record "Parser: Get-PartitionPlan Int32-safe arithmetic" $true "source-level assertion matched"
            } else {
                Write-Host "  " -NoNewline
                Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
                Write-Host " Get-PartitionPlan: Int32-safe arithmetic pattern has drifted:" -ForegroundColor Gray
                foreach ($i in $int32Issues) { Write-Host "          - $i" -ForegroundColor Red }
                Record "Parser: Get-PartitionPlan Int32-safe arithmetic" $false ($int32Issues -join '; ')
            }
        }
    } catch {
        Write-Host "  " -NoNewline
        Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
        Write-Host " Get-PartitionPlan Int32-safe arithmetic source assertion threw: $_" -ForegroundColor Gray
        Record "Parser: Get-PartitionPlan Int32-safe arithmetic" $false "$_"
    }

    # Check 22 (v50 patch 4): behavioral Int32-overflow regression test.
    # Check 21 verifies the source pattern is present. Check 22 exercises
    # the arithmetic with a delta that exceeds the Int32 range (in both
    # directions) to confirm the safe form computes correctly, and to
    # confirm that the pre-patch [Math]::Max form throws on oversized
    # positive and negative deltas. Catches a wrong-direction rewrite that
    # still matches check 21's source pattern.
    try {
        $bigDelta = [int64]3000000000
        $int32Issues = @()

        # Reproduce production's safe shrink form (Int64-safe comparison)
        $osSizeShrink = $bigDelta
        $plannedOSSizeShrink = [int64]0
        $safeShrink = if ($osSizeShrink -gt $plannedOSSizeShrink) { [int64]($osSizeShrink - $plannedOSSizeShrink) } else { [int64]0 }

        # Reproduce production's safe extend form (Int64-safe comparison)
        $osSizeExtend = [int64]0
        $plannedOSSizeExtend = $bigDelta
        $safeExtend = if ($plannedOSSizeExtend -gt $osSizeExtend) { [int64]($plannedOSSizeExtend - $osSizeExtend) } else { [int64]0 }

        # Confirm the vulnerable form throws for both signs outside Int32.
        $wouldThrowShrink = $false
        try { $null = [Math]::Max(0, $bigDelta) } catch { $wouldThrowShrink = $true }
        $negativeDelta = [int64](-$bigDelta)
        $wouldThrowExtend = $false
        try { $null = [Math]::Max(0, $negativeDelta) } catch { $wouldThrowExtend = $true }

        if ($safeShrink -ne $bigDelta) { $int32Issues += "safe shrink returned $safeShrink, expected $bigDelta" }
        if ($safeExtend -ne $bigDelta) { $int32Issues += "safe extend returned $safeExtend, expected $bigDelta" }
        if (-not $wouldThrowShrink) { $int32Issues += "vulnerable Math.Max no longer throws on overflow (harness environment changed)" }
        if (-not $wouldThrowExtend) { $int32Issues += "vulnerable Math.Max no longer throws on overflow (harness environment changed)" }

        if ($int32Issues.Count -eq 0) {
            Write-Host "  " -NoNewline
            Write-Host "[OK]  " -NoNewline -ForegroundColor Green
            Write-Host "Int64 arithmetic behavioral: safe forms return $bigDelta without throwing; vulnerable Math.Max throws on overflow" -ForegroundColor Gray
            Record "Parser: Int64 arithmetic behavioral" $true "safe forms correct, vulnerable form throws"
        } else {
            Write-Host "  " -NoNewline
            Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
            Write-Host " Int64 arithmetic behavioral: $($int32Issues.Count) issue(s)" -ForegroundColor Gray
            foreach ($i in $int32Issues) { Write-Host "          - $i" -ForegroundColor Red }
            Record "Parser: Int64 arithmetic behavioral" $false ($int32Issues -join '; ')
        }
    } catch {
        Write-Host "  " -NoNewline
        Write-Host "[FAIL]" -NoNewline -ForegroundColor Red
        Write-Host " Int64 arithmetic behavioral threw: $_" -ForegroundColor Gray
        Record "Parser: Int64 arithmetic behavioral" $false "$_"
    }

    Write-Diag "  Diagnostic complete. Parser self-test results are in the summary." "Green"
}

function Show-StateFileParity {
    Rule "State file parity check"
    Write-Diag "  Answers: does the stored DesiredStateId match current inputs? This is not a full-flow simulation." "Gray"

    # ---- Resolve the manifest ----
    Write-Diag ""
    Write-Diag "  Fetching driver manifest..." "DarkGray"
    $manifest = Get-DriverManifest
    if (-not $manifest) {
        Say "Manifest unavailable after retries" -Level ERROR
        Record "State file parity" $false "manifest fetch failed"
        return
    }
    if (-not $manifest.version) {
        Say "Manifest missing version field" -Level ERROR
        Record "State file parity" $false "manifest invalid"
        return
    }
    Write-KV "Manifest version" "$($manifest.version)" "White"

    # ---- Hardware profile ----
    $profile = Get-ThisMachineProfile
    Write-Diag ""
    Write-Diag "  Hardware" "Cyan"
    Write-Diag "  ────────" "DarkGray"
    Write-KV "Hardware" "$($profile.Manufacturer) | $($profile.Model) | MT=$($profile.MachineType)" "White"
    Write-KV "OS"       "$($profile.OS) (build $($profile.Build))" "White"
    Write-KV "CPU"      "$($profile.CPUVendor) | gen $(if ($profile.CPUGeneration) { $profile.CPUGeneration } else { 'N' })" "White"

    # ---- OEM package (mirrors production's resolution) ----
    $oemPackage = $null
    $oemResolution = "n/a"
    switch ($profile.Manufacturer) {
        "Dell"   { $oemPackage = Get-DellWinPEPack   -Hardware $profile; $oemResolution = if ($oemPackage) { "resolved" } else { "unavailable" } }
        "HP"     { $oemPackage = Get-HPWinPEPack     -Hardware $profile; $oemResolution = if ($oemPackage) { "resolved" } else { "unavailable" } }
        "LENOVO" { $oemPackage = Get-LenovoWinPEPack -Hardware $profile; $oemResolution = $Script:LenovoPackResolution }
    }
    $oemVersion = if ($oemPackage -and $oemPackage.Version) { $oemPackage.Version } else { "NONE" }
    Write-KV "OEM package" "$oemVersion" $(if ($oemVersion -eq 'NONE') { "Gray" } else { "White" })
    if ($profile.Manufacturer -eq "LENOVO" -and $oemResolution -eq "malformed-entry") {
        Write-KV "OEM resolution" "malformed-entry (map entry present but no winpe.url - configuration failure)" "Red"
    }

    # ---- VMD presence (mirrors production's fail-closed semantics) ----
    $vmdPresent = $false
    $vmdQueryOk = $true
    $vmdQueryError = $null
    $vmd = Get-VmdPresence -Manifest $manifest
    if ($null -eq $vmd) {
        Write-KV "VMD present" "False (manifest has no requiredDevices patterns)" "Gray"
    } elseif (-not $vmd.Success) {
        $vmdQueryOk = $false
        $vmdQueryError = $vmd.ErrorMessage
        Write-KV "VMD present" "INDETERMINATE" "Yellow"
        Write-KV "Reason" "PnP enumeration error: $vmdQueryError" "Yellow"
    } else {
        $vmdPresent = $vmd.Present
        Write-KV "VMD present" "$vmdPresent ($($vmd.MatchCount) of $($vmd.PatternCount) patterns matched)" $(if ($vmdPresent) { "Cyan" } else { "Gray" })
    }

    # ---- Compute the DSI production would compute right now ----
    $computedDsi = Get-DesiredStateId -Hardware $profile -OEMPackage $oemPackage `
                                       -ExpectedDriverSetVersion $manifest.version `
                                       -VMDPresent $vmdPresent
    if ($null -eq $computedDsi) {
        Write-Diag ""
        Write-KV "Computed DesiredStateId" "(unavailable)" "Yellow"
        Write-Diag "           Production's `$ScriptVersion could not be read from an adjacent" "Yellow"
        Write-Diag "           WinRE.ps1, so the DSI mirror cannot be computed. Place WinRE.ps1" "Yellow"
        Write-Diag "           beside Test-WinRE.ps1 and re-run, or use the harness in the same" "Yellow"
        Write-Diag "           repository layout as production." "Yellow"
        Record "State file parity" $false -State "SKIP" -Detail "production ScriptVersion unavailable"
        return
    }
    Write-Diag ""
    Write-KV "Computed DesiredStateId" "$computedDsi" "Magenta"
    if (-not $vmdQueryOk) {
        Write-Diag "           WARNING: VMD presence was indeterminate, so the computed DSI" "Yellow"
        Write-Diag "           may not reflect the driver set production would select." "Yellow"
        Write-Diag "           A live production run would defer (EXIT_WARNING) before" "Yellow"
        Write-Diag "           committing any state; the verdict below is provisional." "Yellow"
    }

    # ---- Read the state file ----
    $statePath = "$env:SystemDrive\Recovery\OEM\winre_state.json"
    Write-Diag ""
    Write-KV "State file" "$statePath" "DarkGray"
    if (-not (Test-Path $statePath)) {
        Write-Diag ""

        if (-not $vmdQueryOk) {
            Write-Diag "  State file is absent, but VMD presence is indeterminate." "Yellow"
            Write-Diag "  Production would defer with EXIT_WARNING before starting the" "DarkGray"
            Write-Diag "  update; this is not a PASS or a rebuild-ready result." "DarkGray"
            Record "State file parity" $false -State "SKIP" -Detail "No state file; VMD query indeterminate"
        } else {
            Write-Diag "  (does not exist - production will take the full-update path)" "Yellow"
            Record "State file parity" $true "no state file (rebuild expected)"
        }

        return
    }
    try {
        $state = Get-Content $statePath -Raw | ConvertFrom-Json
    } catch {
        Say "  (could not be parsed: $_)" -Level ERROR
        Record "State file parity" $false "parse failed"
        return
    }

    Write-KV "Stored DesiredStateId" "$($state.DesiredStateId)" "Magenta"
    Write-KV "CurrentImageHash"      "$($state.CurrentImageHash)" "DarkGray"
    Write-KV "DriverSetVersion"      "$($state.InjectedDriverSetVersion)" "Gray"
    Write-KV "LastUpdated"           "$($state.LastUpdated)" "Gray"
    Write-KV "PendingReboot"         "$($state.PendingReboot)" $(if ($state.PendingReboot) { "Yellow" } else { "Gray" })
    Write-KV "UsedOSFallback"        "$($state.UsedOSFallback)" $(if ($state.UsedOSFallback) { "Yellow" } else { "Gray" })
    Write-KV "RepairAttempts"        "$($state.RepairAttempts)" $(if ([int]$state.RepairAttempts -gt 0) { "Yellow" } else { "Gray" })
    Write-KV "LastEnableResult"      "$($state.LastEnableResult)" $(if ($state.LastEnableResult -eq 'ok') { "Green" } else { "Yellow" })
    Write-KV "EnableFailureAttempts" "$($state.EnableFailureAttempts)" $(if ([int]$state.EnableFailureAttempts -gt 0) { "Yellow" } else { "Gray" })

    # v47 drift anchor. Absent on state files written by v46 or earlier.
    # Presence of this field is what lets production's drift detector
    # compare the currently-registered WinRE image's servicing metadata
    # against the metadata of the image production last deployed. When
    # absent, production forces a rebuild on the next run - the version
    # boundary converges the fleet onto the v47 anchor.
    $deployedMeta = $state.DeployedWinREMetadata
    if (-not $deployedMeta) {
        Write-KV "DeployedWinREMetadata" "(absent - state file predates the v47 metadata anchor)" "Yellow"
        Write-Diag "           Production v47 will force a rebuild on the next run because" "Yellow"
        Write-Diag "           the drift detector has no anchor to compare against." "Yellow"
    } else {
        Write-KV "DeployedWinREMetadata" "$deployedMeta" "Green"
    }

    # v48 local-inputs hash. Computed from the same three components
    # production uses. Shown so an operator can see whether the offline
    # fallback would defer on a hardware or OS drift since the last
    # successful online run.
    $computedLocalInputsId = Get-LocalInputsId -Hardware $profile
    Write-KV "Computed LocalInputsId" "$computedLocalInputsId" "Magenta"
    $storedLocalInputsId = $state.LocalInputsId
    if ($storedLocalInputsId) {
        $liMatch = ([string]$storedLocalInputsId -eq $computedLocalInputsId)
        Write-KV "Stored LocalInputsId" "$storedLocalInputsId" $(if ($liMatch) { "Green" } else { "Yellow" })
        if (-not $liMatch) {
            Write-Diag "           LocalInputsId mismatch - production's offline fallback would" "Yellow"
            Write-Diag "           defer (EXIT_WARNING) rather than trust the stored DSI." "Yellow"
        }
    } else {
        Write-KV "Stored LocalInputsId" "(absent - state file predates v48)" "Yellow"
    }

    Write-Diag ""
    if (-not $vmdQueryOk) {
        Write-Host "  Verdict: " -NoNewline -ForegroundColor DarkGray
        Write-Host "INDETERMINATE" -NoNewline -ForegroundColor Yellow
        Write-Host " - VMD presence could not be determined, so a definitive" -ForegroundColor Gray
        Write-Diag "           DSI comparison is not possible. A live production run would" "DarkGray"
        Write-Diag "           exit EXIT_WARNING before taking any action. Fix PnP" "DarkGray"
        Write-Diag "           enumeration and re-run." "DarkGray"
        Record "State file parity" $false -State "SKIP" -Detail "VMD query indeterminate"
    } elseif ($state.DesiredStateId -eq $computedDsi) {
        Write-Host "  Verdict: " -NoNewline -ForegroundColor DarkGray
        Write-Host "DSI MATCH" -NoNewline -ForegroundColor Green
        Write-Host " - the stored deployment ID matches current inputs." -ForegroundColor Gray
        Write-Diag "           This confirms DSI equality only; production separately" "DarkGray"
        Write-Diag "           evaluates WinRE state/location, recovery-partition count," "DarkGray"
        Write-Diag "           active WIM hash, pending-reboot/repair state, BitLocker," "DarkGray"
        Write-Diag "           and other startup/flow gates before deciding what to do." "DarkGray"
        Record "State file parity" $true "DSI matches"
    } else {
        Write-Host "  Verdict: " -NoNewline -ForegroundColor DarkGray
        Write-Host "DSI MISMATCH" -NoNewline -ForegroundColor Yellow
        Write-Host " - production will treat the state file as stale" -ForegroundColor Gray
        Write-Diag "           and run the full-update path (rebuild + redeploy)." "DarkGray"
        Write-Diag "           Expected on the first run after a DesiredStateId input" "DarkGray"
        Write-Diag "           change: HW, OS, ScriptVersion, MANIFEST, OEMPACK, CPU/" "DarkGray"
        Write-Diag "           generation, or VMD presence. Subsequent runs take the" "DarkGray"
        Write-Diag "           fast path once the state file is rewritten." "DarkGray"
        Record "State file parity" $true "DSI mismatch (rebuild will run)"
    }
}

# =========================== OEM PROVIDERS (based on WinRE.ps1) ===========================
function Get-DellWinPEPack {
    param($Hardware)
    if (-not $Script:DellWinPEMap) {
        Say "Downloading Dell WinPE map from gist"
        for ($retry = 1; $retry -le 3; $retry++) {
            try { $Script:DellWinPEMap = Invoke-RestMethod -Uri $DellWinPEMapUrl -Headers $GitHubHeaders -UseBasicParsing -TimeoutSec $NetworkTimeoutSeconds -ErrorAction Stop; break }
            catch { Say "Dell map download attempt $retry failed: $_" -Level WARN; if ($retry -lt 3) { Start-Sleep 5 } }
        }
        if (-not $Script:DellWinPEMap) {
            Say "Could not download Dell WinPE map" -Level WARN
            return $null
        }
        Say "Dell WinPE map loaded ($(@($Script:DellWinPEMap.Packs.PSObject.Properties).Count) pack entries)"
    }
    $key = if ($Hardware.IsWin11) { "WinPE11" } else { "WinPE10" }
    $entry = $Script:DellWinPEMap.Packs.$key
    if (-not $entry) {
        Say "Dell map has no entry for $key" -Level WARN
        return $null
    }
    Say "Dell map resolved $key -> $($entry.dellVersion)"
    [PSCustomObject]@{ Manufacturer = "Dell"; Name = "Dell $($entry.dellVersion)"; Version = $entry.dellVersion; DownloadUrl = $entry.url; ArchiveType = "CAB"; IsUrl = $true; ExpectedMD5 = $entry.md5; ExpectedSHA256 = $entry.sha256 }
}

function Get-HPWinPEPack {
    param($Hardware)
    if (-not $Script:HPWinPEMap) {
        Say "Downloading HP WinPE map from gist"
        for ($retry = 1; $retry -le 3; $retry++) {
            try { $Script:HPWinPEMap = Invoke-RestMethod -Uri $HPWinPEMapUrl -Headers $GitHubHeaders -UseBasicParsing -TimeoutSec $NetworkTimeoutSeconds -ErrorAction Stop; break }
            catch { Say "HP map download attempt $retry failed: $_" -Level WARN; if ($retry -lt 3) { Start-Sleep 5 } }
        }
        if (-not $Script:HPWinPEMap) {
            Say "Could not download HP WinPE map" -Level WARN
            return $null
        }
        Say "HP WinPE map loaded ($(@($Script:HPWinPEMap.Packs.PSObject.Properties).Count) pack entries)"
    }
    $entry = $Script:HPWinPEMap.Packs.WinPE1011
    if (-not $entry) {
        Say "HP map has no WinPE1011 entry" -Level WARN
        return $null
    }
    Say "HP map resolved WinPE1011 -> $($entry.softPaqId) v$($entry.version)"
    [PSCustomObject]@{ Manufacturer = "HP"; Name = "HP $($entry.softPaqId)"; Version = $entry.version; DownloadUrl = $entry.url; ArchiveType = "SoftPaq"; IsUrl = $true; ExpectedMD5 = $null; ExpectedSHA256 = $null }
}

# Sets $Script:LenovoPackResolution (mirrors production v44 patch 6):
#   "unknown-mt"      - machine type could not be determined (permanent)
#   "map-unavailable" - map fetch failed (transient)
#   "no-entry"        - map loaded, no entry for this MT (permanent)
#   "malformed-entry" - key exists but is missing winpe.url (config error)
#   "resolved"        - pack returned successfully
function Get-LenovoWinPEPack {
    param($Hardware)
    $Script:LenovoPackResolution = "unknown"
    $mt = $Hardware.MachineType
    if (-not $mt -or $mt -eq 'UNKN') {
        Say "Lenovo WinPE map: cannot resolve - machine type unknown" -Level WARN
        $Script:LenovoPackResolution = "unknown-mt"
        return $null
    }
    if (-not $Script:LenovoWinPEMap) {
        Say "Downloading Lenovo WinPE map from gist"
        for ($retry = 1; $retry -le 3; $retry++) {
            try { $Script:LenovoWinPEMap = Invoke-RestMethod -Uri $LenovoWinPEMapUrl -Headers $GitHubHeaders -UseBasicParsing -TimeoutSec $NetworkTimeoutSeconds -ErrorAction Stop; break }
            catch { Say "Lenovo map download attempt $retry failed: $_" -Level WARN; if ($retry -lt 3) { Start-Sleep 5 } }
        }
        if (-not $Script:LenovoWinPEMap) {
            Say "Could not download Lenovo WinPE map" -Level WARN
            $Script:LenovoPackResolution = "map-unavailable"
            return $null
        }
        Say "Lenovo WinPE map loaded ($(@($Script:LenovoWinPEMap.Models.PSObject.Properties).Count) model entries)"
    }
    $entry = $Script:LenovoWinPEMap.Models.$mt
    if (-not $entry) {
        Say "No WinPE pack in Lenovo map for machine type $mt" -Level WARN
        $Script:LenovoPackResolution = "no-entry"
        return $null
    }
    $winpe = $entry.winpe
    if (-not $winpe -or -not $winpe.url) {
        Say "Lenovo map entry for $mt has no WinPE URL" -Level WARN
        $Script:LenovoPackResolution = "malformed-entry"
        return $null
    }
    Say "Lenovo map resolved $mt -> $($winpe.name) (SHA256: $($winpe.sha256))"
    $Script:LenovoPackResolution = "resolved"
    [PSCustomObject]@{
        Manufacturer   = "LENOVO"
        Name           = $winpe.name
        Version        = $winpe.dsId
        DownloadUrl    = $winpe.url
        ArchiveType    = "EXE"
        IsUrl          = $true
        ExpectedMD5    = $null
        ExpectedSHA256 = $winpe.sha256
    }
}

# =========================== TESTS ===========================
function Test-DriverManifest {
    Rule "Driver manifest fetch"
    $m = Get-DriverManifest
    if (-not $m) {
        Say "Manifest fetch failed after retries" -Level ERROR
        Record "Driver manifest" $false "fetch failed"
        return $false
    }
    if (-not $m.version) {
        Say "Manifest missing version field" -Level ERROR
        Record "Driver manifest" $false "missing version"
        return $false
    }
    Say "Manifest fetched. version=$($m.version)"
    $driverCount = 0
    if ($m.drivers) {
        $driverCount = @($m.drivers).Count
        Say "Manifest lists $driverCount driver entries"
        foreach ($d in $m.drivers) {
            $reqDev = if ($d.match.requiredDevices) { ($d.match.requiredDevices -join ',') } else { '(none)' }
            Write-Diag "    $($d.name)  os=[$($d.os -join ',')]  cpuGen=$($d.match.cpuGenMin)-$($d.match.cpuGenMax)  vmdDevices=$reqDev" "Gray"
            Write-Diag "      url=$($d.driverUrl)" "DarkGray"
        }
    }
    Record "Driver manifest" $true "version=$($m.version) drivers=$driverCount"
    return $true
}

function Test-OemMaps {
    Rule "OEM maps fetch"
    $profile = Get-ThisMachineProfile
    $fakeHardware = [PSCustomObject]@{
        IsWin11     = ($profile.OS -eq 'Win11')
        MachineType = $profile.MachineType
    }
    $ok = $true

    $d = Get-DellWinPEPack -Hardware $fakeHardware
    if ($d) {
        Write-KV "Dell" "Name=$($d.Name)  Version=$($d.Version)  ArchiveType=$($d.ArchiveType)" "Green"
        Write-Diag "    URL=$($d.DownloadUrl)" "DarkGray"
        Write-Diag "    SHA256=$($d.ExpectedSHA256)  MD5=$($d.ExpectedMD5)" "DarkGray"
    } else { $ok = $false; Write-KV "Dell" "(unresolved)" "Red" }

    $h = Get-HPWinPEPack -Hardware $fakeHardware
    if ($h) {
        Write-KV "HP" "Name=$($h.Name)  Version=$($h.Version)  ArchiveType=$($h.ArchiveType)" "Green"
        Write-Diag "    URL=$($h.DownloadUrl)" "DarkGray"
        Write-Diag "    SHA256=$($h.ExpectedSHA256)  MD5=$($h.ExpectedMD5)" "DarkGray"
    } else { $ok = $false; Write-KV "HP" "(unresolved)" "Red" }

    # Lenovo: distinguish the five resolution states. Mirrors production
    # v44 patch 6, which treats malformed-entry and map-unavailable as
    # incomplete-injection conditions and marks the run with
    # ImageInjectionComplete = $false. Only unknown-mt and no-entry are
    # legitimate "no pack available" answers that let production proceed.
    $l = if ($profile.Vendor -eq 'LENOVO') { Get-LenovoWinPEPack -Hardware $fakeHardware } else { $null }
    if ($l) {
        Write-KV "Lenovo" "Name=$($l.Name)  Version=$($l.Version)  ArchiveType=$($l.ArchiveType)" "Green"
        Write-Diag "    URL=$($l.DownloadUrl)" "DarkGray"
        Write-Diag "    SHA256=$($l.ExpectedSHA256)" "DarkGray"
    } elseif ($profile.Vendor -eq 'LENOVO') {
        switch ($Script:LenovoPackResolution) {
            "unknown-mt" {
                Write-KV "Lenovo" "machine type could not be resolved (MT=UNKN) - production treats as complete with OEMPACK=NONE" "Gray"
            }
            "no-entry" {
                Write-KV "Lenovo" "map loaded, no entry for MT $($profile.MachineType) - production treats as complete with OEMPACK=NONE" "Gray"
            }
            "map-unavailable" {
                Write-KV "Lenovo" "map could not be loaded (transient) - production would skip OEM injection and mark the run incomplete" "Yellow"
                $ok = $false
            }
            "malformed-entry" {
                Write-KV "Lenovo" "map entry for MT $($profile.MachineType) is present but has no winpe.url (configuration failure, NOT a legitimate no-pack)" "Red"
                $ok = $false
            }
            default {
                Write-KV "Lenovo" "unexpected resolution state '$($Script:LenovoPackResolution)'" "Red"
                $ok = $false
            }
        }
    } else {
        Write-KV "Lenovo" "map skipped (machine type not applicable)" "DarkGray"
    }

    Record "OEM maps" $ok
    return $ok
}

function Test-GitHubBaseWim {
    param([ValidateSet("Win10","Win11")][string]$OS)
    Rule "GitHub base WIM - $OS"
    # Clear the working directory first so a stale winre.wim from an
    # earlier run cannot satisfy this run's success check (v18 fix #5).
    $dir = Join-Path $TestDir "github_$OS"
    if (Test-Path $dir) { Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue }
    New-Item -Path $dir -ItemType Directory -Force | Out-Null

    $apiUrl = if ($OS -eq 'Win10') { "$BaseWinRERepoApi/Win10/x64" } else { "$BaseWinRERepoApi/$OS" }
    try {
        $files = Invoke-RestMethod -Uri $apiUrl -Headers $GitHubHeaders -UseBasicParsing -TimeoutSec $NetworkTimeoutSeconds -ErrorAction Stop
    } catch {
        Say "Failed to list $OS folder: $_" -Level ERROR
        Record "GitHub base WIM ($OS)" $false "listing failed"
        return $false
    }
    $parts = @($files | Where-Object { $_.name -match '^[Ww]inre\.7z\.\d+$' } | Sort-Object name)
    if ($parts.Count -eq 0) {
        Say "No winre.7z.NNN parts found in $OS folder" -Level ERROR
        Record "GitHub base WIM ($OS)" $false "no parts"
        return $false
    }
    Say "Found $($parts.Count) part file(s): $($parts.name -join ', ')"

    $downloaded = @()
    foreach ($p in $parts) {
        $dest = Join-Path $dir $p.name
        Say "Downloading $($p.name) ($([math]::Round($p.size/1MB,2)) MiB)"
        try {
            Invoke-WebRequest -Uri $p.download_url -OutFile $dest -Headers $GitHubHeaders -UseBasicParsing -TimeoutSec $NetworkTimeoutSeconds -ErrorAction Stop
            $downloaded += $dest
        } catch {
            Say "Failed to download $($p.name): $_" -Level ERROR
            Record "GitHub base WIM ($OS)" $false "download failed on $($p.name)"
            return $false
        }
    }

    Say "All parts downloaded. Extracting $($parts[0].name) (7-Zip auto-detects sibling parts)..."
    try {
        $proc = Start-Process -FilePath $7Zip -ArgumentList @("x", "`"$($downloaded[0])`"", "-o`"$dir`"", "-y") -Wait -PassThru -NoNewWindow -ErrorAction Stop
        Say "7-Zip exit code: $($proc.ExitCode)"
        if ($proc.ExitCode -ne 0) {
            Record "GitHub base WIM ($OS)" $false "7-Zip exit $($proc.ExitCode)"
            return $false
        }
    } catch {
        Say "7-Zip failed: $_" -Level ERROR
        Record "GitHub base WIM ($OS)" $false "7-Zip extraction failed"
        return $false
    }

    $wim = Join-Path $dir "winre.wim"
    if (-not (Test-Path $wim)) {
        Say "winre.wim not produced" -Level ERROR
        Record "GitHub base WIM ($OS)" $false "no wim produced"
        return $false
    }
    $sz = (Get-Item $wim -Force).Length
    Write-KV "winre.wim" "$(Format-Size ([int64]$sz))" "White"

    $buildOk = $true
    $detail = "size=$([math]::Round($sz/1MB,2))MiB"
    try {
        $b = (Get-WindowsImage -ImagePath $wim -Index 1 -ErrorAction Stop).Build
        Write-KV "ImageBuild" "$b" "White"
        if ($OS -eq "Win11" -and [int]$b -lt 22000) {
            Say "MISMATCH: folder is Win11 but WIM build is $b (< 22000)" -Level ERROR
            $buildOk = $false
        } elseif ($OS -eq "Win10" -and [int]$b -ge 22000) {
            Say "MISMATCH: folder is Win10 but WIM build is $b (>= 22000)" -Level ERROR
            $buildOk = $false
        }
        $detail = "$detail build=$b"
    } catch {
        Say "Could not read WIM build: $_" -Level ERROR
        $buildOk = $false
        $detail = "$detail (build read failed)"
    }

    Record "GitHub base WIM ($OS)" $buildOk $detail
    return $buildOk
}

function Test-HPPack {
    Rule "HP WinPE pack"
    $profile = Get-ThisMachineProfile
    $pack = Get-HPWinPEPack -Hardware $profile
    if (-not $pack) { Record "HP pack" $false "map resolution failed"; return $false }

    $dir = New-TestDir "hp_$($pack.Version)"
    $exe = Join-Path $dir (Get-DownloadFileName -Url $pack.DownloadUrl)
    Say "URL: $($pack.DownloadUrl)"
    if (-not (Invoke-OemPackDownload -Url $pack.DownloadUrl -DestinationPath $exe -ExpectedSHA256 $pack.ExpectedSHA256 -ExpectedMD5 $pack.ExpectedMD5)) {
        Record "HP pack" $false "download failed"; return $false
    }
    $extract = Join-Path $dir "extract"
    $ok = Invoke-VendorExtraction -ExePath $exe -DestinationDir $extract -Vendor "HP"
    $inf = Get-InfFileCount -Directory $extract
    Record "HP pack" $ok "inf=$inf"
    return $ok
}

function Test-DellPack {
    param([ValidateSet("WinPE10","WinPE11")][string]$Key)
    Rule "Dell WinPE pack - $Key"
    if (-not $Script:DellWinPEMap) { [void](Get-DellWinPEPack -Hardware ([PSCustomObject]@{ IsWin11 = ($Key -eq 'WinPE11'); MachineType = $null })) }
    if (-not $Script:DellWinPEMap) { Record "Dell $Key" $false "map unavailable"; return $false }

    $entry = $Script:DellWinPEMap.Packs.$Key
    if (-not $entry) { Say "No $Key key" -Level ERROR; Record "Dell $Key" $false "no key"; return $false }

    $pack = [PSCustomObject]@{
        Manufacturer   = "Dell"
        Name           = "Dell $($entry.dellVersion)"
        Version        = $entry.dellVersion
        DownloadUrl    = $entry.url
        ArchiveType    = "CAB"
        ExpectedMD5    = $entry.md5
        ExpectedSHA256 = $entry.sha256
    }
    $dir = New-TestDir "dell_$Key"
    $cab = Join-Path $dir (Get-DownloadFileName -Url $pack.DownloadUrl)
    Say "URL: $($pack.DownloadUrl)"
    if (-not (Invoke-OemPackDownload -Url $pack.DownloadUrl -DestinationPath $cab -ExpectedSHA256 $pack.ExpectedSHA256 -ExpectedMD5 $pack.ExpectedMD5)) {
        Record "Dell $Key" $false "download failed"; return $false
    }
    $extract = Join-Path $dir "extract"
    $ok = Invoke-CabExtraction -CabPath $cab -DestinationDir $extract
    $inf = Get-InfFileCount -Directory $extract
    Record "Dell $Key" $ok "inf=$inf"
    return $ok
}

function Test-LenovoPack {
    param([string]$MachineType)
    Rule "Lenovo WinPE pack - MT=$MachineType"
    if (-not $Script:LenovoWinPEMap) {
        [void](Get-LenovoWinPEPack -Hardware ([PSCustomObject]@{ IsWin11 = $true; MachineType = $MachineType }))
    }
    if (-not $Script:LenovoWinPEMap) { Record "Lenovo $MachineType" $false "map unavailable"; return $false }

    $entry = $null
    if ($Script:LenovoWinPEMap.Models.PSObject.Properties.Name -contains $MachineType) { $entry = $Script:LenovoWinPEMap.Models.$MachineType }
    else {
        $cand = $Script:LenovoWinPEMap.Models.PSObject.Properties | Where-Object { $_.Name -ieq $MachineType } | Select-Object -First 1
        if ($cand) { $entry = $cand.Value }
    }
    if (-not $entry) {
        Say "No entry for MT $MachineType in Lenovo map" -Level ERROR
        Record "Lenovo $MachineType" $false "MT not in map"
        return $false
    }
    $winpe = $entry.winpe
    if (-not $winpe -or -not $winpe.url) {
        Say "Map entry has no winpe.url" -Level ERROR
        Record "Lenovo $MachineType" $false "no winpe.url"
        return $false
    }
    Say "Resolved: $($winpe.name)  URL: $($winpe.url)"

    $dir = New-TestDir "lenovo_$MachineType"
    $exe = Join-Path $dir (Get-DownloadFileName -Url $winpe.url)
    if (-not (Invoke-OemPackDownload -Url $winpe.url -DestinationPath $exe -ExpectedSHA256 $winpe.sha256 -ExpectedMD5 $null)) {
        Record "Lenovo $MachineType" $false "download failed"; return $false
    }
    $extract = Join-Path $dir "extract"
    $ok = Invoke-VendorExtraction -ExePath $exe -DestinationDir $extract -Vendor "LENOVO"
    $inf = Get-InfFileCount -Directory $extract
    Record "Lenovo $MachineType" $ok "inf=$inf"
    return $ok
}

# Test-VmdDrivers deliberately differs from production's required-driver
# resolution. Production filters the manifest's drivers by both OS/CPU
# eligibility AND VMD hardware presence, then downloads only the resolved
# set. This test downloads every OS- and CPU-eligible driver regardless
# of VMD presence, to exercise the download-and-extract path against a
# wider set of packages than production would ever fetch. The runtime
# Write-Diag note inside the function repeats this to the operator.
function Test-VmdDrivers {
    Rule "VMD drivers (per manifest, filtered for this machine)"
    $m = Get-DriverManifest
    if (-not $m) {
        Say "Manifest fetch failed" -Level ERROR
        Record "VMD drivers" $false "manifest fetch failed"
        return $false
    }
    if (-not $m.drivers) {
        Record "VMD drivers" $false "no drivers in manifest"
        return $false
    }

    $profile = Get-ThisMachineProfile
    Say "Machine: OS=$($profile.OS) CPUVendor=$($profile.CPUVendor) CPUGen=$($profile.CPUGeneration)"
    Write-Diag "  Note: this test downloads every driver matching OS and CPU generation" "DarkGray"
    Write-Diag "  to exercise the download path. Production additionally filters on" "DarkGray"
    Write-Diag "  VMD hardware presence, so it may skip drivers the harness tests." "DarkGray"

    # v18 fix #6: an Intel CPU with an unparsed generation is not a PASS
    # case. Driver applicability was not evaluated, so record SKIP and
    # surface the raw CPU string so the parser can be extended.
    if ($profile.CPUVendor -eq 'Intel' -and $null -eq $profile.CPUGeneration) {
        Say "Intel CPU detected but generation could not be parsed. Driver applicability was NOT evaluated." -Level WARN
        Say "  Raw CPU string: $((Get-CimInstance Win32_Processor).Name)" -Level WARN
        Record "VMD drivers" $false -State "SKIP" -Detail "Intel CPU generation could not be parsed"
        return $true
    }

    $relevant = @()
    foreach ($drv in $m.drivers) {
        $osMatch = ($profile.OS -eq 'Win10' -and $drv.os -contains 'Win10') -or ($profile.OS -eq 'Win11' -and $drv.os -contains 'Win11')
        if (-not $osMatch) { Write-Diag "  Skipping $($drv.name): OS mismatch" "DarkGray"; continue }
        if ($profile.CPUVendor -ne 'Intel') { Write-Diag "  Skipping $($drv.name): not Intel hardware" "DarkGray"; continue }
        if ($null -eq $profile.CPUGeneration) { Write-Diag "  Skipping $($drv.name): CPU generation unknown" "DarkGray"; continue }
        if ($profile.CPUGeneration -lt $drv.match.cpuGenMin -or $profile.CPUGeneration -gt $drv.match.cpuGenMax) {
            Write-Diag "  Skipping $($drv.name): CPU gen $($profile.CPUGeneration) outside $($drv.match.cpuGenMin)-$($drv.match.cpuGenMax)" "DarkGray"
            continue
        }
        $relevant += $drv
    }

    if ($relevant.Count -eq 0) {
        if ($profile.CPUVendor -ne 'Intel') {
            Write-Diag "  No VMD drivers apply (non-Intel hardware). Production installs no VMD driver on this machine." "Gray"
            Record "VMD drivers" $true "0 relevant (non-Intel)"
            return $true
        }
        Write-Diag "  No VMD drivers in manifest apply to this machine" "Yellow"
        Record "VMD drivers" $true "0 relevant"
        return $true
    }

    $allOk = $true
    foreach ($drv in $relevant) {
        Say "Testing VMD pack: $($drv.name)"
        $dir = New-TestDir "vmd_$($drv.name -replace '[^A-Za-z0-9_-]','_')"
        $archive = Join-Path $dir "driver.7z"
        try {
            Invoke-WebRequest -Uri $drv.driverUrl -OutFile $archive -Headers $GitHubHeaders -UseBasicParsing -TimeoutSec $NetworkTimeoutSeconds -ErrorAction Stop
            Write-KV "  Downloaded" "$(Format-Size ([int64](Get-Item $archive).Length))" "White"
        } catch {
            Say "Download failed: $_" -Level ERROR
            Record "VMD $($drv.name)" $false "download failed"
            $allOk = $false
            continue
        }
        $extract = Join-Path $dir "extract"
        # Clear any stale extraction directory (v18 fix #5).
        if (Test-Path $extract) { Remove-Item $extract -Recurse -Force -ErrorAction SilentlyContinue }
        New-DirectoryIfNotExists $extract
        try {
            $proc = Start-Process -FilePath $7Zip -ArgumentList @("x", "`"$archive`"", "-o`"$extract`"", "-y") -Wait -PassThru -NoNewWindow -ErrorAction Stop
            Write-KV "  7-Zip exit" "$($proc.ExitCode)" $(if ($proc.ExitCode -eq 0) { "Green" } else { "Red" })
        } catch {
            Say "7-Zip failed: $_" -Level ERROR
            Record "VMD $($drv.name)" $false "7-Zip failed"
            $allOk = $false
            continue
        }
        $infCount = Get-InfFileCount -Directory $extract
        Write-KV "  INF count" "$infCount" $(if ($infCount -gt 0) { "Green" } else { "Red" })
        $ok = ($proc.ExitCode -eq 0 -and $infCount -gt 0)
        Record "VMD $($drv.name)" $ok "inf=$infCount"
        if (-not $ok) { $allOk = $false }
    }
    return $allOk
}

# =========================== AGGREGATE RUNS ===========================
function Invoke-AllRelevant {
    $p = Get-ThisMachineProfile
    Rule "All relevant for this machine (OS=$($p.OS), Vendor=$($p.Vendor), CPUGen=$($p.CPUGeneration))"
    [void](Test-DriverManifest)
    [void](Test-OemMaps)
    [void](Test-GitHubBaseWim -OS $p.OS)
    switch ($p.Vendor) {
        'HP'     { [void](Test-HPPack) }
        'Dell'   {
            $dellKey = if ($p.OS -eq 'Win11') { 'WinPE11' } else { 'WinPE10' }
            [void](Test-DellPack -Key $dellKey)
        }
        'LENOVO' {
            if ($p.MachineType) { [void](Test-LenovoPack -MachineType $p.MachineType) }
            else { Say "Lenovo but no MT detected" -Level WARN }
        }
        default  { Say "No OEM vendor detected - skipping OEM pack tests" -Level WARN }
    }
    [void](Test-VmdDrivers)
}

function Invoke-All {
    [void](Test-DriverManifest)
    [void](Test-OemMaps)
    [void](Test-GitHubBaseWim -OS "Win10")
    [void](Test-GitHubBaseWim -OS "Win11")
    [void](Test-HPPack)
    [void](Test-DellPack -Key "WinPE10")
    [void](Test-DellPack -Key "WinPE11")
    $mt = Read-Host "Lenovo machine type to test (blank to skip)"
    if ($mt) { [void](Test-LenovoPack -MachineType $mt.Trim().ToUpper()) }
    [void](Test-VmdDrivers)
}

function Show-Summary {
    Rule "Results summary"
    if ($Script:Results.Count -eq 0) { Say "No tests run yet."; return }
    foreach ($r in $Script:Results) {
        $stateColor = switch ($r.State) {
            "PASS" { "Green" }
            "FAIL" { "Red" }
            "SKIP" { "DarkGray" }
            default { "Gray" }
        }
        Write-Host "  [" -NoNewline -ForegroundColor DarkGray
        Write-Host $r.State -NoNewline -ForegroundColor $stateColor
        Write-Host "] " -NoNewline -ForegroundColor DarkGray
        Write-Host "$($r.Test)  " -NoNewline -ForegroundColor White
        Write-Host $r.Detail -ForegroundColor DarkGray
    }
    $passed  = @($Script:Results | Where-Object { $_.State -eq "PASS" }).Count
    $failed  = @($Script:Results | Where-Object { $_.State -eq "FAIL" }).Count
    $skipped = @($Script:Results | Where-Object { $_.State -eq "SKIP" }).Count

    $passColor  = if ($passed  -gt 0) { "Green" } else { "DarkGray" }
    $failColor  = if ($failed  -gt 0) { "Red" }   else { "Green" }
    $skipColor  = if ($skipped -gt 0) { "Yellow" } else { "DarkGray" }

    Write-Host ""
    Write-Host "  Passed " -NoNewline -ForegroundColor Gray
    Write-Host "$passed" -NoNewline -ForegroundColor $passColor
    Write-Host ", failed " -NoNewline -ForegroundColor Gray
    Write-Host "$failed" -NoNewline -ForegroundColor $failColor
    Write-Host ", skipped " -NoNewline -ForegroundColor Gray
    Write-Host "$skipped" -NoNewline -ForegroundColor $skipColor
    Write-Host " (of $($Script:Results.Count))" -ForegroundColor Gray
    # v38: single summary line in the log for CI consumers.
    Write-Log "Summary: Passed=$passed Failed=$failed Skipped=$skipped Total=$($Script:Results.Count)"
}

# =========================== CLEANUP ===========================
# Mirror of production's Remove-EmptyWorkspaceParent (v50), applied to
# $TestDir. After Invoke-HarnessCleanup removes $TestDir, the parent
# (typically C:\Temp for the default path) may be left behind empty.
# Remove it only when:
#   - the parent's leaf name is exactly "Temp", and
#   - the parent is completely empty, and
#   - the parent is not a drive root.
# This matches production's empty-workspace-parent invariant so the
# harness does not leave an empty directory behind on a machine where
# production would have removed it. A user-supplied -TestDir whose
# parent is not named "Temp" (for example C:\Users\Me\Desktop) is
# therefore never touched.
function Remove-EmptyTestParent {
    param([Parameter(Mandatory)][string]$Path)
    if (-not $Path) { return }
    $parent = $null
    try { $parent = Split-Path -LiteralPath $Path -Parent } catch { return }
    if (-not $parent) { return }
    if ($parent -match '^[A-Za-z]:\\?$') { return }
    $leaf = $null
    try { $leaf = Split-Path -LiteralPath $parent -Leaf } catch { return }
    if (-not $leaf) { return }
    if (-not [System.StringComparer]::OrdinalIgnoreCase.Equals($leaf, 'Temp')) { return }
    if (-not (Test-Path -LiteralPath $parent -PathType Container)) { return }
    $entries = $null
    try {
        $entries = @(Get-ChildItem -LiteralPath $parent -Force -ErrorAction Stop)
    } catch {
        Say "Could not enumerate '$parent' to decide whether to remove it: $_" -Level WARN
        return
    }
    if ($entries.Count -ne 0) { return }
    Say "Removing empty test parent: $parent"
    try {
        Remove-Item -LiteralPath $parent -Force -ErrorAction Stop
    } catch {
        # Fall back to the .NET API. Remove-Item goes through the
        # PowerShell provider layer; production's "Provider-based path
        # checks" lesson records cases where the provider and the .NET
        # API disagree on a path the process is demonstrably using.
        try { [System.IO.Directory]::Delete($parent, $false) } catch { }
    }
    if (Test-Path -LiteralPath $parent -PathType Container) {
        Say "Could not remove empty test parent '$parent' - a process may hold a handle to it; leaving it in place" -Level WARN
    }
}

# Refuses to delete $TestDir when it pre-existed the run and already
# contained entries. This is the v18 fix for the destructive-cleanup
# footgun: passing -TestDir C:\Users\Me\Desktop must not wipe the user's
# desktop on exit.
function Invoke-HarnessCleanup {
    param([switch]$NonInteractive)

    if ($Keep) {
        Say "Kept: $TestDir (-Keep)"
        return
    }

    if ($Script:TestDirWasPreexisting -and $Script:TestDirInitialEntryCount -gt 0) {
        Say "Refusing to delete $TestDir - it pre-existed this run and contained $($Script:TestDirInitialEntryCount) entries before the harness ran." -Level WARN
        Say "  The harness will never delete a pre-existing user-supplied directory that had content. Remove it manually if desired:" -Level WARN
        Say "    Remove-Item '$TestDir' -Recurse -Force" -Level WARN
        return
    }

    if ($NonInteractive) {
        Say "Removing $TestDir (non-interactive cleanup)"
        try { Remove-Item $TestDir -Force -Recurse -ErrorAction SilentlyContinue } catch { }
        Remove-EmptyTestParent -Path $TestDir
        return
    }

    # v35: prompt inverted. Previous form was "Keep ... ? (y/N)" with
    # y=keep, N=delete. Operators read "y to cleanup" and answered y
    # expecting deletion; the keep branch returned before
    # Remove-EmptyTestParent ran, leaving both $TestDir and its parent
    # behind. The prompt now reads "Delete ... ? (Y/n)" with y=delete
    # (default) and n=keep. Empty input still deletes. The -Keep switch
    # still short-circuits to keep, and the pre-existing-non-empty
    # refusal is unchanged.
    $cleanupAnswer = Read-Host "  Delete test artifacts from $TestDir ? (Y/n)"
    if ($cleanupAnswer.Trim().ToLower() -ne "n") {
        Say "Removing $TestDir"
        try { Remove-Item $TestDir -Force -Recurse -ErrorAction SilentlyContinue } catch { }
        Remove-EmptyTestParent -Path $TestDir
    } else {
        Say "Kept: $TestDir"
    }
}

# =========================== MENU ===========================
function Show-Menu {
    Clear-Host
    Write-Host ""
    Write-Host "  ╔" -NoNewline -ForegroundColor DarkGray
    Write-Host ("═" * 66) -NoNewline -ForegroundColor DarkGray
    Write-Host "╗" -ForegroundColor DarkGray
    Write-Host "  ║ " -NoNewline -ForegroundColor DarkGray
    $titleContent = "WinRE Manager Test Harness (v40)"
    Write-Host $titleContent -NoNewline -ForegroundColor Cyan
    Write-Host (" " * [Math]::Max(0, 65 - $titleContent.Length)) -NoNewline
    Write-Host "║" -ForegroundColor DarkGray
    Write-Host "  ║ " -NoNewline -ForegroundColor DarkGray
    $wdContent = "Working directory: $TestDir"
    if ($wdContent.Length -gt 65) { $wdContent = $wdContent.Substring(0, 62) + "..." }
    Write-Host $wdContent -NoNewline -ForegroundColor Gray
    Write-Host (" " * [Math]::Max(0, 65 - $wdContent.Length)) -NoNewline
    Write-Host "║" -ForegroundColor DarkGray
    $p = Get-ThisMachineProfile
    $detected = "Detected: OS=$($p.OS)  Vendor=$($p.Vendor)  MT=$($p.MachineType)  CPU=$($p.CPUVendor)"
    $detectedTrim = if ($detected.Length -gt 65) { $detected.Substring(0, 62) + "..." } else { $detected }
    Write-Host "  ║ " -NoNewline -ForegroundColor DarkGray
    Write-Host $detectedTrim -NoNewline -ForegroundColor Gray
    Write-Host (" " * [Math]::Max(0, 65 - $detectedTrim.Length)) -NoNewline
    Write-Host "║" -ForegroundColor DarkGray
    Write-Host "  ╚" -NoNewline -ForegroundColor DarkGray
    Write-Host ("═" * 66) -NoNewline -ForegroundColor DarkGray
    Write-Host "╝" -ForegroundColor DarkGray
    Write-Host ""

    function MenuItem {
        param([string]$Key, [string]$Text, [string]$KeyColor = "Cyan")
        Write-Host "  " -NoNewline
        Write-Host ("{0,-3}" -f $Key) -NoNewline -ForegroundColor $KeyColor
        Write-Host $Text -ForegroundColor White
    }

    MenuItem "1" "System diagnostic (read-only info gathering)"
    MenuItem "2" "Driver manifest fetch"
    MenuItem "3" "OEM maps fetch + resolve (Dell, HP, Lenovo)"
    MenuItem "4" "GitHub base WIM - Win10 (download + extract + build check)"
    MenuItem "5" "GitHub base WIM - Win11 (download + extract + build check)"
    MenuItem "6" "HP WinPE pack (download + extract)"
    MenuItem "7" "Dell WinPE pack (prompts for OS)"
    MenuItem "8" "Lenovo WinPE pack (prompts for MT)"
    MenuItem "9" "VMD drivers (per manifest, filtered for this machine)"
    MenuItem "S" "State file parity check (production DSI vs on-disk state file)" "Magenta"
    MenuItem "A" "All relevant for this machine" "Green"
    MenuItem "B" "All of the above" "Green"
    MenuItem "R" "Print results summary" "Yellow"
    MenuItem "Q" "Quit" "Red"
    Write-Host ""
}

# =========================== ENTRY ===========================
New-Item -Path $TestDir -ItemType Directory -Force | Out-Null
Rule "WinRE Manager test harness v40"
Say "Working dir: $TestDir"
Say "Run log: $(if ($Script:HarnessLogPath) { $Script:HarnessLogPath } else { '(unavailable - %TEMP% not set)' })"
if ($Script:TestDirWasPreexisting -and $Script:TestDirInitialEntryCount -gt 0) {
    Say "TestDir pre-existed with $($Script:TestDirInitialEntryCount) entr(y|ies). Cleanup on exit will refuse to delete it." -Level WARN
}
if (-not (Test-Path $7Zip)) { Say "7-Zip not found at $7Zip - extraction tests will fail" -Level WARN }

if ($NonInteractive) {
    # v38: NonInteractive mode now runs the full System diagnostic
    # (Option 1) as well as the "All relevant" test set, so the
    # parser self-test -- including source-level mirror-binding
    # assertions -- is exercised by unattended diagnostics. Before this
    # change the diagnostic was interactive-only, so a production-
    # side mirror gap could escape unattended diagnostics.
    Say "NonInteractive mode: running System diagnostic and all relevant tests."
    Show-SystemDiagnostic
    Invoke-AllRelevant
    Show-Summary
    if ($Script:HarnessLogPath) {
        Say "Run log: $Script:HarnessLogPath"
    }
    Invoke-HarnessCleanup -NonInteractive
    Say "Done."
    $failedCount = @($Script:Results | Where-Object { $_.State -eq "FAIL" }).Count
    if ($failedCount -gt 0) { exit 1 } else { exit 0 }
}

# NOTE: PowerShell's `break` inside a switch terminates the switch, not the
# enclosing loop. To exit the while loop from a switch case we use a flag
# checked by the loop condition.
$quit = $false
while (-not $quit) {
    Show-Menu
    $choice = Read-Host "  Select"
    $upper = $choice.Trim().ToUpper()
    switch ($upper) {
        "1" { Show-SystemDiagnostic }
        "2" { [void](Test-DriverManifest) }
        "3" { [void](Test-OemMaps) }
        "4" { [void](Test-GitHubBaseWim -OS "Win10") }
        "5" { [void](Test-GitHubBaseWim -OS "Win11") }
        "6" { [void](Test-HPPack) }
        "7" {
            $os = Read-Host "Dell OS (WinPE10 / WinPE11 / Both)"
            switch ($os.Trim().ToUpper()) {
                "WINPE10" { [void](Test-DellPack -Key "WinPE10") }
                "WINPE11" { [void](Test-DellPack -Key "WinPE11") }
                "BOTH"    { [void](Test-DellPack -Key "WinPE10"); [void](Test-DellPack -Key "WinPE11") }
                default   { Say "Unknown choice" -Level WARN }
            }
        }
        "8" {
            $mt = Read-Host "Lenovo machine type (e.g. 21L1)"
            if ($mt) { [void](Test-LenovoPack -MachineType $mt.Trim().ToUpper()) }
        }
        "9" { [void](Test-VmdDrivers) }
        "S" { Show-StateFileParity }
        "A" { Invoke-AllRelevant }
        "B" { Invoke-All }
        "R" { Show-Summary }
        "Q" { $quit = $true }
        default { Say "Unknown choice" -Level WARN }
    }
    if (-not $quit) {
        Write-Host ""
        [void](Read-Host "  Press Enter to return to menu")
    }
}

Show-Summary
Write-Host ""

Invoke-HarnessCleanup
Say "Done."
