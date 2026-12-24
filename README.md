# UHD 620 Overdrive

A general-purpose Windows PC optimizer with diagnostics, reversible cleanup controls, privacy options, and performance tools. Intel UHD 620 systems are an initial hardware target.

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
2. Gaming — save per-game process profiles, detect matching running processes, apply temporary Normal or AboveNormal priority, track changed process IDs, and restore original priority while the process remains open.
3. Diagnose — collect CPU load and clock information, RAM usage, GPU driver details, logical-volume free space, provider-reported physical-disk health, battery estimates, uptime, and active power plan.
4. Privacy & AI — manage individual per-user controls for advertising ID, tailored experiences, consumer suggestions, Windows tips, suggested app installs, Settings suggestions and Widgets visibility.
5. AI Controls — inspect documented Windows AI policies and packages; reversibly disable supported per-user legacy Copilot, Click to Do and Recall snapshot-saving policies. Machine-wide Paint AI and Notepad AI policies can also be disabled when the app is explicitly run as administrator; these are backed up and can be restored.
6. Startup — inspect sign-in launch entries and reversibly disable or restore supported per-user startup apps.
7. Scheduled Tasks — inspect scheduled tasks and reversibly enable/disable supported third-party or custom tasks.
8. Power Plan — inspect existing Windows power plans, switch between them with confirmation, and restore the previously active plan.
9. Live Monitor — read-only CPU load, memory use, battery estimates, fixed-volume free space, and active power plan snapshots refreshed every 2.5 seconds.
10. Processes — inspect running-process RAM, cumulative CPU time, thread count, publisher, executable path and conservative safety classification.
11. Storage — inspect fixed-volume capacity/free space, Windows-reported disk details, provider-reported physical-disk health, and safe cleanup guidance.
12. Maintenance — launch built-in Windows Storage, Windows Update and Disk Cleanup tools, plus confirmed read-only SFC/DISM integrity checks.
13. Driver & Device — inspect Plug-and-Play device status and Windows-reported driver provider/version/date/INF/signature; open Device Manager and Windows Update without installing drivers.
14. Gaming Session — start a reversible session using the current or another installed Windows power plan; restore the saved original plan when finished or recover it after an unexpected app exit.
15. Optional game profiles — save conservative per-game recommendations and temporary process settings; Foxhole is one example test workload, not the product's focus.
16. Optional frame pacing — capture PresentMon frame-time data, review saved captures, compare sessions and open the original CSV.

## First milestone
Native PowerShell/Windows Forms MVP: hardware inventory, diagnostic export, safe optimization preview, reversible privacy controls, gaming process priority, and a local change log.

## Current safety and recovery features
- Each registry change writes a JSON snapshot before the value is changed.
- The Privacy & AI tab lists saved registry snapshots.
- A user can select and restore one snapshot at a time; restore is confirmed and restricted to the current user's `HKCU:\Software` tree.
- Restore preserves the original registry value type and removes values that did not exist before the optimization.
- The Privacy & AI tab includes independent reversible checkboxes for advertising ID, tailored experiences, selected consumer suggestions, Windows tips, suggested app installation preference, Settings suggestions, Widgets taskbar icon visibility, and a per-user Copilot policy override where supported. Each change saves a registry snapshot first. These preferences affect optional per-user experiences; they are not a blanket telemetry or background-service shutdown.
- Each checkbox change asks for confirmation, saves a registry snapshot first, and refreshes the backup list.
- A read-only scan reports the Windows build, selected per-user privacy values, Copilot and Widgets package presence, and a cautious NPU name hint.
- The AI Controls tab inventories documented Windows AI policies for legacy Copilot, Click to Do, Recall snapshot saving, Paint Cocreator, Paint Generative Fill, Paint Image Creator and Notepad AI. It also searches installed-app registry entries and running process names for common third-party AI products (ChatGPT, Claude, Gemini, Perplexity, Ollama, LM Studio, ComfyUI and related tools); this is a name-based candidate inventory, not proof that an app uses AI. It exposes reversible per-user policy controls for legacy Copilot, Click to Do and Recall snapshot saving, plus administrator-only machine-wide controls for Paint and Notepad AI; every change is confirmed and backed up first.
- Microsoft marks the legacy Windows Copilot policy as deprecated, and explicitly notes it does not control the newer Copilot app experience. The Copilot package is detected but not automatically uninstalled. Paint AI controls use machine-wide policies on supported Windows Pro/Enterprise/Education/IoT editions and Windows builds; Notepad AI uses a machine-wide policy on supported Windows 11 and Notepad versions. Run the app as administrator to change them. The app backs up each registry value before writing and allows restoring the prior value through the backup list.
- Disabling Recall snapshot saving can delete snapshots already saved by Recall, as documented by Microsoft; the app warns before applying that policy. It does not remove the Recall optional component. Third-party AI applications are not globally controlled: use their own settings or Windows Installed Apps, opened by the AI Controls tab.
- Windows build and NPU status are informational, not disable-able features. The Widgets checkbox controls taskbar icon visibility only; it does not uninstall Widgets.
- The Startup tab inventories current-user and machine-wide Run entries plus Startup-folder items. It only changes current-user `HKCU:\Software\Microsoft\Windows\CurrentVersion\Run` values; machine-wide and folder entries are view-only.
- Startup Impact Analyzer adds read-only target-path, file-version, publisher/signature (when available), and purpose heuristics. It does not measure actual boot delay or attribute CPU/RAM use to an individual startup entry. It never changes startup configuration.
- The Processes tab is read-only. It sorts processes by current working-set RAM, displays cumulative CPU seconds (not live CPU percentage), and shows path/publisher metadata when access is permitted. Windows components and session-0 processes are marked protected; user applications are advised to be closed through their own UI. The tool never terminates processes.
- The Storage tab reports fixed-volume capacity and free space, flags low-space volumes, and displays Windows storage-provider media/health details when available. Cleanup advice points to built-in Windows controls and manual review; the app never deletes files.
- The Maintenance tab opens Windows Storage and Windows Update settings, and launches Disk Cleanup only for manual review. Confirmed SFC `/verifyonly`, DISM `/CheckHealth`, and DISM `/ScanHealth` checks run in a separate elevated Command Prompt; the app does not run repair commands or delete files.
- The Driver & Device tab reads Windows Plug-and-Play and signed-driver inventories, highlights reported device problem codes, and provides links to Device Manager and Windows Update. It does not decide that a driver is outdated based on date alone and never downloads, installs, removes or modifies drivers.
- Gaming Session can optionally switch to an already-installed Windows power plan after confirmation. It writes a dedicated recovery record before changing the plan, verifies activation and restoration, and offers recovery after an unexpected app exit. It does not close processes, change security settings, alter clocks/voltage, or automatically modify game settings. High-performance plans may increase heat, fan noise and battery drain.
- The Gaming tab includes a Foxhole starter profile for Intel UHD 620: 1280×720, Low graphics guidance and Normal process priority. Its guide recommends repeatable quiet-area, frontline and busy-battle tests. The profile is advisory only; it does not edit Foxhole settings, and the current monitor does not capture FPS, frame times, GPU utilization or temperatures.
- Disabled per-user startup entries are saved as JSON recovery records under `%LOCALAPPDATA%\UHD620Overdrive\DisabledStartup` and can be re-enabled from the app.
- The Scheduled Tasks tab lists scheduled tasks and protects tasks under Microsoft paths or with Microsoft authors. It only disables non-Microsoft third-party/custom tasks after confirmation, saving the prior enabled state first.
- Task recovery records are stored under `%LOCALAPPDATA%\UHD620Overdrive\TaskRecovery`; restoring re-enables the existing task and never recreates or edits its definition.
- Backups and logs are stored under `%LOCALAPPDATA%\UHD620Overdrive`.


### Power plan safety
- Only existing plans reported by Windows are selectable.
- The previously active plan is saved before the first switch and can be restored from the Power Plan tab. The app verifies the active plan after switching and keeps the recovery file if verification fails.
- The tool does not alter processor limits, voltage, boost settings, or hidden power values.
- The restore file is stored at `%LOCALAPPDATA%\\UHD620Overdrive\\PowerPlanRecovery.json`.
- High-performance plans can increase heat, fan noise, and battery use; this is especially relevant on a thin laptop.
- If the original plan is removed outside this tool, restore cannot recreate it.

### Gaming profiles
- Per-game profiles are stored in `%LOCALAPPDATA%\\UHD620Overdrive\\game-profiles.json` and can be saved, loaded, updated, or deleted from the Gaming tab.
- Each profile stores a process priority plus a suggested resolution (720p, 1366×768, 1600×900, or native/game default) and a Low or Balanced graphics preset.
- The Graphics Guide gives practical in-game recommendations for shadows, ambient occlusion, reflections, anti-aliasing, textures, and frame-rate caps. These are saved recommendations, not automatic changes to game settings.
- The app can enumerate visible application windows and show their process names, PIDs, and window titles. The user must select the correct game; window visibility is only a heuristic and does not prove that an application is a game.
- Selecting a detected application fills its process name and automatically loads a matching saved profile when one exists. This avoids manually typing common process names.
- Applying process priority is manual and affects only matching processes that are already running. Only Normal and AboveNormal priority are offered; Realtime and High are intentionally excluded.
- The app records each process's original priority and can restore it on request or when the app closes. If the game exits first, Windows destroys that process and its temporary priority setting; the monitor detects the exit and clears the recovery record.
- The optional Performance Monitor samples matching game processes every 2.5 seconds, records process CPU time as a percentage of total logical CPU capacity and aggregate working-set memory, and appends JSON Lines to `%LOCALAPPDATA%\\UHD620Overdrive\\game-performance.jsonl`. Stop displays session averages and peaks. It is observational only; it does not inject into the game, capture frames/FPS, or measure GPU utilization or temperatures.
- The Performance History viewer reads the local JSONL log, groups samples into approximate sessions using process names and gaps in timestamps, and shows sample count plus average/peak CPU and working-set RAM. Select exactly two sessions to compare their averages. Session boundaries are inferred (not separately recorded), and comparisons do not establish FPS, GPU load, temperatures, or that a settings change caused a difference.
- The Optimization Advisor uses the latest recorded session and, when available, the previous session for the same process to provide conservative UHD 620 in-game settings suggestions and compare CPU/RAM averages.
- The Live Monitor refreshes Windows-reported total CPU load, system memory use, battery estimates, and the active power plan about every two seconds. Its compact CPU/memory trend contains only the latest 24 samples from the current app session and is not persisted. It never changes settings. Its observations are not proof of a bottleneck or causation; GPU load, FPS, frame times, and temperatures are not measured.
- Profiles do not launch games, change game files, kill processes, or modify services.

### Live system monitor
- The Live Monitor tab refreshes a read-only snapshot every 2.5 seconds: Windows-reported processor load, total/used/available physical memory, battery estimates where available, fixed-volume free space, and the active Windows power plan.
- CPU load and battery/runtime values depend on Windows provider reporting and may be unavailable. This is a lightweight polling view, not a high-resolution performance recorder.
- GPU utilization and CPU/GPU temperatures are explicitly not queried. No sensor readings are inferred from unrelated values.

### Synthetic benchmark
- The Diagnose tab includes a short CPU arithmetic test and a small memory-copy throughput test.
- Results are saved locally to `benchmark-history.jsonl`; the user can explicitly save a comparison baseline to `benchmark-baseline.json`.
- Comparisons report relative throughput changes against that saved run. Repeat tests under similar power, temperature, and background-load conditions for more useful comparisons.
- These are lightweight PowerShell synthetic tests, not game/FPS, GPU, storage, thermal, or professional hardware benchmarks. They are not stress tests and should not be treated as proof that a game will gain a particular frame rate.

## Automated validation
- GitHub Actions runs on Windows and parses `UHD620-Overdrive.ps1` for PowerShell syntax errors on relevant pushes and pull requests.
- The workflow also checks for key recovery functions and guards against selected destructive service, task, and process commands.
- This is source-level validation only. It does not launch the Windows Forms app, benchmark the UHD 620, or replace testing on the target laptop.

## Known limitations
- Driver inventory depends on Windows Plug-and-Play and signed-driver providers. Missing dates/providers do not prove a driver is outdated; problem codes need device-specific investigation. Driver updates are manual and should come from the PC/component manufacturer's exact support page or reviewed Windows Update optional updates.
- Maintenance commands run in separate elevated console windows after confirmation. Their output must be reviewed by the user; the app does not interpret results or perform SFC/DISM repairs.
- Storage health and media-type data depend on the Windows storage provider and may be missing or generic. The analyzer does not run SMART self-tests, benchmark drive speed, estimate SSD remaining life, or perform cleanup.
- Process classification is heuristic and cannot guarantee that an unfamiliar process is safe to close. The process viewer does not measure per-process CPU percentage, GPU usage, temperature, or startup impact.
- Startup analysis is a metadata and heuristic review, not a boot-time benchmark. Windows does not provide a reliable per-entry startup delay measurement through this inventory.
- This is an early MVP, not a complete hardware optimizer.
- The main optimization button applies six optional per-user Windows preferences after confirmation; the Privacy & AI tab also exposes each preference as an individual reversible toggle.
- GPU live utilization/temperature and CPU temperature are not queried; the Live Monitor labels these unavailable rather than inventing readings. Battery design-capacity wear analysis, Windows service controls and actual Windows-version-aware policy controls are not implemented yet. Physical-disk health and battery readings depend on what the Windows hardware provider exposes. Scheduled task management is deliberately limited to non-Microsoft tasks.
- Recall is not conclusively assessed; eligibility and availability depend on supported hardware, Windows edition/build, region, and rollout.
- The script has not been executed on the target Windows 11 computer; validate it on the target machine before relying on it.

### GPU compatibility diagnostics
- The GPU Compatibility tab performs read-only inventory of the Intel/UHD adapter, driver version/date/provider/INF, Windows-reported driver signature, Device Manager status code, current display mode and refresh rate, and the DirectX runtime version when available.
- The tab gives conservative in-game settings guidance for Intel UHD Graphics 620, including starting at 720p/Low and adjusting expensive effects first.
- Integrated graphics share system memory. The Windows-reported AdapterRAM field is not a dedicated VRAM measurement or a safe memory-allocation limit.
- The DirectX runtime version is not a Direct3D feature-level test. Feature-level support is explicitly reported as not queried; no compatibility guarantee is inferred.
- This is diagnostic guidance only. It does not install drivers, alter registry settings, change clocks/voltage, force driver overrides, or modify VRAM allocation.


### Frame pacing analyzer
- Optional PresentMon integration: the user selects an existing `PresentMon.exe` file; the app does not download or install third-party binaries.
- Captures 60 seconds for the selected running game process and analyzes per-frame presentation timing from the generated CSV.
- Reports average frame time, average FPS derived from mean frame time, 95th/99th/99.9th percentile frame times, and approximate 1%/0.1% low FPS. Results are saved locally under `%LOCALAPPDATA%\UHD620Overdrive\FramePacing` and summarized in `frame-pacing-history.jsonl`.
- Requires a compatible PresentMon console build and the game to be rendering during capture. Some systems/builds may require the user to launch the app with appropriate permissions; the tool does not silently elevate. No driver changes or game injection are performed.
- Frame-time metrics depend on the PresentMon version and available presentation events. Compare the same game scene, settings and capture duration. The analyzer does not guarantee that a particular frame rate is achievable.


### Frame pacing history and comparisons
- The Gaming tab provides a comparison dashboard for saved PresentMon captures. It reads valid JSONL summaries, skips malformed records, and lists game process, capture time, frame count, average FPS derived from mean frame time, P99 frame time and approximate 1% low.
- Select exactly two captures to view the A-minus-B differences for average FPS, P99 frame time and approximate 1% low. The dashboard can open a selected original CSV when it still exists.
- Comparisons are descriptive only. For useful results, keep the game scene, capture duration, in-game settings, Windows power plan, background load and PresentMon version consistent. Differences do not prove a setting caused a performance change. CSV files and history remain local under `%LOCALAPPDATA%\\UHD620Overdrive`.


### Frame-pacing history and comparison
- The Gaming tab includes a history viewer for saved PresentMon captures. It skips malformed JSONL records and shows timestamp, game process, frame count, average FPS derived from mean frame time, approximate 1% low and P99 frame time.
- Select exactly two captures to see the descriptive differences in average FPS, approximate 1% low and P99 frame time. A selected capture's original CSV can be opened in the default application.
- Compare like-for-like scenes and conditions: same game area, resolution, graphics settings, capture duration, power plan and PresentMon version. Foxhole battles can vary substantially with player count, server activity and background load.
- The comparison does not attribute a change to a graphics setting and does not measure GPU utilization or temperature. Keep original CSV files if you want to re-analyze a capture later.


### Frame capture labels
- Each PresentMon run can include an optional user-entered label such as `720p Low — frontline`, `720p Low — quiet area`, or `720p Low — busy battle`.
- Labels are stored with the local frame-pacing summary and shown in the history list and A/B comparison, making test conditions easier to identify later.
- Labels are manual notes only. The app does not automatically detect the game's resolution, graphics preset, map area, player count, or battle intensity; enter accurate notes and keep other test conditions consistent.


### Windows clutter controls
- The Privacy & AI tab exposes separate toggles for Windows tips (`SoftLandingEnabled`), suggested app installation preference (`SilentInstalledAppsEnabled`), and Settings suggestions (`SystemPaneSuggestionsEnabled`), in addition to the existing advertising ID, tailored experiences, consumer content suggestion, Widgets icon and Copilot policy controls.
- Every change is individually confirmed and backed up before writing. The controls target current-user preferences only; exact behavior and availability vary across Windows editions/builds. They do not uninstall existing apps, disable Windows services, stop security protections, or guarantee that every suggestion surface is removed.
- Unchecking a control writes the corresponding allow/default preference value; use the saved backup restore option to return to the exact prior registry state, including an originally absent value.


### AI policy references
- [Windows AI Policy CSP](https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-windowsai) documents Click to Do and Paint AI policy support and edition/build requirements.
- [Manage AI features in Notepad](https://learn.microsoft.com/en-us/windows/client-management/manage-notepad) documents the machine-wide `DisableAIFeatures` policy and supported Notepad version.
- [Manage Recall for Windows clients](https://learn.microsoft.com/en-us/windows/client-management/manage-recall) documents Recall snapshot policy behavior, including deletion of previously saved snapshots when the disable policy is applied.
- [Manage Windows Copilot](https://learn.microsoft.com/en-us/windows/client-management/manage-windows-copilot) explains the newer Copilot app experience and the deprecation of the legacy policy.

- Third-party AI apps are not forcibly uninstalled or terminated. Review candidates, use the Installed Apps shortcut or the app's own settings, and use the Startup tab to inspect supported startup entries. Process-name matches are heuristic and do not establish what an application is doing.
