---
name: Bug report
about: Report an unexpected result in WinRE Manager.
labels: ['bug', 'needs-triage']
---

<!-- For vulnerabilities, use https://github.com/ArthurJDurand/WinRE-Manager/security/advisories/new instead.
Remove account names, machine identifiers, personal paths, network addresses and secrets.
Do not upload a recovery image, credentials, a BitLocker key or an entire configuration file. -->

## What happened?

<!-- What did you expect? What happened instead? Include the exact error message. -->

## How did you run it?

- Release or commit and script name:
- Menu option or redacted command:
- Exit code and summary (Result, Decision, Why, Next action):
- Was this the first run, a retry or a scheduled task?

## Your PC

- Windows version and build:
- Make and model (include Lenovo machine type if known):
- Windows PowerShell or PowerShell 7, and administrator or SYSTEM:
- Physical PC, VM or native VHD/VHDX boot:

## Evidence

<!-- Share only relevant, redacted lines, including the first failure and nearby context.
Main menu 4 shows C:\ProgramData\OEM\Logs\WinRE-Manager.log.
For System diagnostic, use main menu 2, then 1 in the test window.
The harness log is %TEMP%\WinRE-TestHarness.log. Do not rerun a destructive action to collect evidence. -->

## If this concerns recovery storage or an interrupted repair

<!-- Skip what you cannot safely check. Do not delete the pending files or change partitions. -->

- Windows RE status and location from reagentc /info:
- Disk layout, GPT/MBR, sizes, free space and any intervening partitions:
- BitLocker VolumeStatus and ProtectionStatus for Windows and recovery (no keys):
- Last completed step, pending phase, retry reason and resume task status if known:

[What else to include for a specific failure](https://arthurjdurand.github.io/WinRE-Manager/troubleshooting.html#reporting-a-bug)
