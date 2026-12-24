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
5. Startup — inspect sign-in launch entries and reversibly disable or restore supported per-user startup apps.

## First milestone
Native PowerShell/Windows Forms MVP: hardware inventory, diagnostic export, safe optimization preview, reversible privacy controls, gaming process priority, and a local change log.

## Current safety and recovery features
- Each registry change writes a JSON snapshot before the value is changed.
- The Privacy & AI tab lists saved registry snapshots.
- A user can select and restore one snapshot at a time; restore is confirmed and restricted to the current user's `HKCU:\Software` tree.
- Restore preserves the original registry value type and removes values that did not exist before the optimization.
- The Privacy & AI tab includes reversible checkboxes for the per-user advertising ID, tailored-experiences preference, selected consumer suggestions, Widgets taskbar icon visibility, and a per-user Copilot policy override where supported.
- Each checkbox change asks for confirmation, saves a registry snapshot first, and refreshes the backup list.
- A read-only scan reports the Windows build, selected per-user privacy values, Copilot and Widgets package presence, and a cautious NPU name hint.
- Windows build and NPU status are information, not disable-able features. The Widgets checkbox controls taskbar icon visibility only; it does not uninstall Widgets. The Copilot policy may be ignored on some editions/builds and does not uninstall the app. Recall is not conclusively assessed and is not changed.
- The Startup tab inventories current-user and machine-wide Run entries plus Startup-folder items. It only changes current-user `HKCU:\Software\Microsoft\Windows\CurrentVersion\Run` values; machine-wide and folder entries are view-only.
- Disabled per-user startup entries are saved as JSON recovery records under `%LOCALAPPDATA%\UHD620Overdrive\DisabledStartup` and can be re-enabled from the app.
- Backups and logs are stored under `%LOCALAPPDATA%\UHD620Overdrive`.

## Known limitations
- This is an early MVP, not a complete hardware optimizer.
- The main optimization button still changes only three optional per-user Windows settings; additional checkboxes are separate, opt-in controls.
- GPU telemetry, temperature monitoring, benchmark comparisons, Windows service controls, scheduled-task controls, and actual Windows-version-aware policy controls are not implemented yet.
- Recall is not conclusively assessed; eligibility and availability depend on supported hardware, Windows edition/build, region, and rollout.
- The script has not been executed on the target Windows 11 computer; validate it on the target machine before relying on it.
