# UHD 620 Overdrive

A Windows 11 performance, gaming, diagnostics, and privacy-control utility initially targeting Intel UHD 620 systems.

## Hardware target
- Intel Core i5-8365U
- Intel UHD Graphics 620
- 16 GB system RAM
- Windows 11

## Principles
- Measure before changing settings.
- Prefer documented Windows settings and policies.
- Never disable Defender, Windows Update, Firewall, or essential security services.
- No unsafe overclocking, voltage changes, or fake VRAM unlocks.
- Back up reversible settings and log every change.
- Preview changes before applying them.

## Modules
1. Optimize — safe, reversible Windows and graphics configuration.
2. Gaming — identify a game process and apply temporary priority.
3. Diagnose — collect CPU, RAM, GPU/driver, power-plan, storage, and available thermal data.
4. Privacy & AI — manage optional telemetry, advertising ID, optional consumer AI features, and background apps with OS-version detection.

## First milestone
Native PowerShell/Windows Forms MVP: hardware inventory, diagnostic export, safe optimization preview, reversible privacy controls, gaming process priority, and a local change log.

## Current safety and recovery features
- Each registry change writes a JSON snapshot before the value is changed.
- The Privacy & AI tab lists saved registry snapshots.
- A user can select and restore one snapshot at a time; restore is confirmed and restricted to the current user's `HKCU:\Software` tree.
- Restore preserves the original registry value type and removes values that did not exist before the optimization.
- A read-only Privacy & AI scan reports the Windows build, selected per-user privacy values, Copilot and Widgets package presence, and a cautious NPU name hint.
- The scan distinguishes package presence from feature activity and does not disable, remove, or change anything.
- Backups and logs are stored under `%LOCALAPPDATA%\UHD620Overdrive`.

## Known limitations
- This is an early MVP, not a complete hardware optimizer.
- The current optimization changes only three optional per-user Windows settings.
- GPU telemetry, temperature monitoring, benchmark comparisons, startup-app controls, and actual Windows-version-aware policy controls are not implemented yet.
- Recall is not conclusively assessed; eligibility and availability depend on supported hardware, Windows edition/build, region, and rollout.
- The script has not been executed on the target Windows 11 computer; validate it on the target machine before relying on it.
