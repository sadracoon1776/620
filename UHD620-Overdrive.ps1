# CI parse validation trigger.
# UHD 620 Overdrive - initial PowerShell Windows Forms MVP
$ErrorActionPreference = 'Stop'
$Root = Join-Path $env:LOCALAPPDATA 'UHD620Overdrive'
$script:GameProfilesFile = Join-Path $Root 'game-profiles.json'
$Backup = Join-Path $Root 'Backups'
$script:DisabledStartup = Join-Path $Root 'DisabledStartup'
$script:TaskRecovery = Join-Path $Root 'TaskRecovery'
New-Item -ItemType Directory -Force -Path $script:DisabledStartup,$script:TaskRecovery | Out-Null
$Log = Join-Path $Root 'changes.log'
New-Item -ItemType Directory -Force -Path $Backup | Out-Null
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

function Log([string]$s) {
  $line = "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $s"
  Add-Content -LiteralPath $Log -Value $line
  if ($script:logBox) { $script:logBox.AppendText($line + [Environment]::NewLine) }
}
function Inventory {
  $collected=(Get-Date).ToString('o')
  $os=Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
  $cpu=Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
  $gpu=Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object {$_.Name -match 'Intel|UHD'} | Select-Object -First 1
  $gpuSignedDriver=$null
  if($gpu -and $gpu.PNPDeviceID){
    try{$gpuSignedDriver=Get-CimInstance Win32_PnPSignedDriver -ErrorAction Stop|Where-Object {$_.DeviceID -eq $gpu.PNPDeviceID}|Select-Object -First 1}
    catch{Log "Signed graphics driver details unavailable: $($_.Exception.Message)"}
  }
  $directXVersion='Not reported'
  try{$directXVersion=(Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\DirectX' -Name Version -ErrorAction Stop).Version}catch{}
  $logicalDisks=@()
  try{
    $logicalDisks=@(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction Stop | ForEach-Object {
      [pscustomobject]@{Drive=$_.DeviceID;Volume=$_.VolumeName;FileSystem=$_.FileSystem;SizeGB=if($_.Size){[math]::Round($_.Size/1GB,1)}else{$null};FreeGB=if($_.FreeSpace){[math]::Round($_.FreeSpace/1GB,1)}else{0};FreePercent=if($_.Size -gt 0){[math]::Round(100*$_.FreeSpace/$_.Size,1)}else{$null}}
    })
  }catch{Log "Logical disk inventory unavailable: $($_.Exception.Message)"}
  $physicalDisks=@()
  try{
    if(Get-Command Get-PhysicalDisk -ErrorAction SilentlyContinue){
      $physicalDisks=@(Get-PhysicalDisk -ErrorAction Stop | ForEach-Object {
        [pscustomobject]@{FriendlyName=$_.FriendlyName;MediaType=[string]$_.MediaType;BusType=[string]$_.BusType;HealthStatus=[string]$_.HealthStatus;OperationalStatus=(@($_.OperationalStatus) -join ', ');SizeGB=if($_.Size){[math]::Round($_.Size/1GB,1)}else{$null}}
      })
    }
  }catch{Log "Physical disk health inventory unavailable: $($_.Exception.Message)"}
  $batteries=@()
  try{
    $batteries=@(Get-CimInstance Win32_Battery -ErrorAction Stop | ForEach-Object {
      [pscustomobject]@{Name=$_.Name;Status=[string]$_.Status;EstimatedChargePercent=$_.EstimatedChargeRemaining;BatteryStatus=$_.BatteryStatus;EstimatedRunTimeMinutes=$_.EstimatedRunTime}
    })
  }catch{Log "Battery inventory unavailable: $($_.Exception.Message)"}
  $memoryTotalGB=[math]::Round($os.TotalVisibleMemorySize/1MB,2)
  $memoryFreeGB=[math]::Round($os.FreePhysicalMemory/1MB,2)
  $memoryUsedGB=[math]::Round($memoryTotalGB-$memoryFreeGB,2)
  $memoryUsedPercent=if($memoryTotalGB -gt 0){[math]::Round(100*$memoryUsedGB/$memoryTotalGB,1)}else{$null}
  $uptime=New-TimeSpan -Start $os.LastBootUpTime -End (Get-Date)
  $activePowerPlan='Unavailable'
  try{$activePowerPlan=(powercfg /getactivescheme 2>$null) -join ' '}catch{}
  [pscustomobject]@{
    Computer=$env:COMPUTERNAME
    Collected=$collected
    Windows=[pscustomobject]@{Edition=$os.Caption;Version=$os.Version;Build=$os.BuildNumber;LastBoot=$os.LastBootUpTime;UptimeHours=[math]::Round($uptime.TotalHours,1)}
    Processor=[pscustomobject]@{Name=if($cpu){$cpu.Name}else{'Not detected'};Cores=if($cpu){$cpu.NumberOfCores}else{$null};Threads=if($cpu){$cpu.NumberOfLogicalProcessors}else{$null};CurrentClockMHz=if($cpu){$cpu.CurrentClockSpeed}else{$null};MaxClockMHz=if($cpu){$cpu.MaxClockSpeed}else{$null};LoadPercent=if($cpu){$cpu.LoadPercentage}else{$null}}
    Memory=[pscustomobject]@{TotalGB=$memoryTotalGB;UsedGB=$memoryUsedGB;AvailableGB=$memoryFreeGB;UsedPercent=$memoryUsedPercent}
    Graphics=[pscustomobject]@{Name=if($gpu){$gpu.Name}else{'Not detected'};DriverVersion=if($gpu){$gpu.DriverVersion}else{'Not detected'};DriverDate=if($gpu){$gpu.DriverDate}else{$null};DriverProvider=if($gpuSignedDriver){$gpuSignedDriver.DriverProviderName}else{'Not reported'};DriverINF=if($gpuSignedDriver){$gpuSignedDriver.InfName}else{'Not reported'};DriverSigned=if($gpuSignedDriver){$gpuSignedDriver.IsSigned}else{$null};Status=if($gpu){$gpu.Status}else{'Not detected'};DeviceErrorCode=if($gpu){$gpu.ConfigManagerErrorCode}else{$null};CurrentRefreshRate=if($gpu){$gpu.CurrentRefreshRate}else{$null};VideoMode=if($gpu){$gpu.VideoModeDescription}else{'Not reported'};DirectXRuntimeVersion=$directXVersion;AdapterRAMBytes=if($gpu){$gpu.AdapterRAM}else{$null};VideoProcessor=if($gpu){$gpu.VideoProcessor}else{$null};Note='Adapter RAM is the value reported by Windows; it is not a measurement of shared system memory or a safe VRAM limit. DirectX runtime version does not establish supported feature levels.'}
    Storage=[pscustomobject]@{LogicalVolumes=$logicalDisks;PhysicalDisks=$physicalDisks;PhysicalHealthNote=if($physicalDisks.Count -eq 0){'Physical disk health data is unavailable through the current Windows storage provider.'}else{'Health values are provider-reported and do not replace a manufacturer diagnostic or backup.'}}
    Battery=[pscustomobject]@{Devices=$batteries;Note=if($batteries.Count -eq 0){'No battery telemetry was returned; this is normal on desktops or some systems/providers.'}else{'Windows-reported battery estimates; design capacity and full-charge capacity are not available from this basic query.'}}
    PowerPlan=$activePowerPlan
  }
}
function GetStorageHealthReport {
  $volumes=@()
  try{
    foreach($disk in @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction Stop)){
      $size=[double]$disk.Size;$free=[double]$disk.FreeSpace
      $freePercent=if($size -gt 0){[math]::Round(100*$free/$size,1)}else{$null}
      $status='Space level looks comfortable'
      if($size -le 0){$status='Capacity not reported'}
      elseif($freePercent -lt 10 -or ($free/1GB) -lt 5){$status='Critical: very little free space'}
      elseif($freePercent -lt 15 -or ($free/1GB) -lt 10){$status='Warning: low free space'}
      $volumes+=,[pscustomobject]@{Drive=$disk.DeviceID;Label=$disk.VolumeName;FileSystem=$disk.FileSystem;SizeGB=if($size -gt 0){[math]::Round($size/1GB,1)}else{$null};FreeGB=[math]::Round($free/1GB,1);UsedGB=if($size -gt 0){[math]::Round(($size-$free)/1GB,1)}else{$null};FreePercent=$freePercent;Status=$status}
    }
  }catch{Log "Storage volume scan failed: $($_.Exception.Message)"}
  $physical=@()
  try{
    if(Get-Command Get-PhysicalDisk -ErrorAction SilentlyContinue){
      foreach($disk in @(Get-PhysicalDisk -ErrorAction Stop)){
        $physical+=,[pscustomobject]@{Name=$disk.FriendlyName;MediaType=[string]$disk.MediaType;BusType=[string]$disk.BusType;Health=[string]$disk.HealthStatus;OperationalStatus=(@($disk.OperationalStatus)-join ', ');SizeGB=if($disk.Size){[math]::Round($disk.Size/1GB,1)}else{$null};CanPool=$disk.CanPool}
      }
    }
  }catch{Log "Physical storage health scan unavailable: $($_.Exception.Message)"}
  $drives=@()
  try{
    foreach($disk in @(Get-CimInstance Win32_DiskDrive -ErrorAction Stop)){
      $drives+=,[pscustomobject]@{Model=$disk.Model;InterfaceType=$disk.InterfaceType;MediaType=$disk.MediaType;Status=$disk.Status;SizeGB=if($disk.Size){[math]::Round([double]$disk.Size/1GB,1)}else{$null};Partitions=$disk.Partitions}
    }
  }catch{Log "Disk device details unavailable: $($_.Exception.Message)"}
  $warnings=@()
  foreach($volume in $volumes){if($volume.Status -like 'Critical*' -or $volume.Status -like 'Warning*'){$warnings+=('{0}: {1} free ({2}%); {3}' -f $volume.Drive,$volume.FreeGB,$volume.FreePercent,$volume.Status)}}
  foreach($disk in $physical){if($disk.Health -and $disk.Health -notin @('Healthy','Unknown','Unspecified')){$warnings+=('{0}: provider reports health {1}.' -f $disk.Name,$disk.Health)}}
  if($physical.Count -eq 0){$warnings+='Physical-disk health provider unavailable; no hardware-health conclusion can be made.'}
  [pscustomobject]@{
    Collected=(Get-Date).ToString('o')
    Volumes=$volumes
    PhysicalDisks=$physical
    DiskDevices=$drives
    Warnings=$warnings
    CleanupRecommendations=@(
      'Review Windows Settings > System > Storage > Temporary files before removing anything.',
      'Use Storage Sense only after reviewing its categories and retention settings.',
      'Uninstall applications you recognize and no longer use through Windows Settings > Apps.',
      'Move or back up large personal videos, downloads and project archives before deleting originals.',
      'Do not delete Windows, Program Files, driver, recovery, or unfamiliar application folders manually.'
    )
    Limitations='Health and media-type values depend on Windows storage providers and may be unavailable or generic. This scan does not run SMART self-tests, benchmark drive speed, estimate SSD remaining life, or delete files.'
  }
}
function UpdateStorageHealthReport {
  try{
    $report=GetStorageHealthReport
    $script:storageOutput.Text=$report|ConvertTo-Json -Depth 6
    $script:storageUpdated.Text=('Last scanned: '+$report.Collected)
    if($report.Warnings.Count -gt 0){Log ('Storage scan completed with warnings: '+($report.Warnings -join '; '))}
    else{Log 'Storage and drive-space scan completed.'}
  }catch{
    $script:storageOutput.Text="Storage scan failed: $($_.Exception.Message)"
    $script:storageUpdated.Text='Scan failed'
    Log "Storage scan failed: $($_.Exception.Message)"
  }
}

function OpenMaintenancePage([string]$uri,[string]$label) {
  try{
    Start-Process -FilePath $uri -ErrorAction Stop
    Log "Opened Windows maintenance page: $label"
  }catch{
    Log "Could not open $label - $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show("Could not open $label." + [Environment]::NewLine + $_.Exception.Message,'Maintenance center')|Out-Null
  }
}
function StartMaintenanceCheck([ValidateSet('SFC Verify','DISM Check','DISM Scan')][string]$check) {
  $commands=@{
    'SFC Verify'='sfc.exe /verifyonly'
    'DISM Check'='DISM.exe /Online /Cleanup-Image /CheckHealth'
    'DISM Scan'='DISM.exe /Online /Cleanup-Image /ScanHealth'
  }
  $command=$commands[$check]
  $answer=[Windows.Forms.MessageBox]::Show("This opens an elevated Command Prompt to run:" + [Environment]::NewLine + [Environment]::NewLine + $command + [Environment]::NewLine + [Environment]::NewLine + 'This check does not intentionally repair or replace files. It may take several minutes. Review the output in the separate window. Continue?','Confirm system check',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question)
  if($answer -ne [Windows.Forms.DialogResult]::Yes){return}
  try{
    Start-Process -FilePath 'cmd.exe' -ArgumentList @('/k',$command) -Verb RunAs -ErrorAction Stop|Out-Null
    Log "Started user-approved maintenance check: $command"
  }catch{
    Log "Maintenance check did not start ($command): $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show("The check did not start." + [Environment]::NewLine + $_.Exception.Message,'Maintenance center')|Out-Null
  }
}
function OpenDiskCleanup {
  try{
    $cleaner=Get-Command cleanmgr.exe -ErrorAction SilentlyContinue
    if(-not $cleaner){throw 'Disk Cleanup (cleanmgr.exe) was not found on this Windows installation.'}
    $answer=[Windows.Forms.MessageBox]::Show('Disk Cleanup will open separately. Review every category and its description before selecting anything; do not remove items you do not understand. Continue?','Open Disk Cleanup',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning)
    if($answer -ne [Windows.Forms.DialogResult]::Yes){return}
    Start-Process -FilePath $cleaner.Source -ErrorAction Stop|Out-Null
    Log 'Opened Disk Cleanup for manual review; no cleanup was initiated by this app.'
  }catch{
    Log "Disk Cleanup unavailable: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Disk Cleanup')|Out-Null
  }
}

function GetGamingSessionRecoveryPath { Join-Path $Root 'GamingSessionRecovery.json' }
function GetActivePowerPlan {
  $plans=@(GetPowerPlanEntries|Where-Object Active)
  if($plans.Count -ne 1){throw 'Windows did not report exactly one active power plan.'}
  return $plans[0]
}
function RefreshGamingSessionPlans {
  $script:gamingSessionPlans=@(GetPowerPlanEntries)
  $script:gamingSessionPlan.Items.Clear()
  [void]$script:gamingSessionPlan.Items.Add('Keep current plan')
  foreach($plan in $script:gamingSessionPlans){[void]$script:gamingSessionPlan.Items.Add("$($plan.Name) — $($plan.Guid)")}
  $script:gamingSessionPlan.SelectedIndex=0
  $recovery=GetGamingSessionRecoveryPath
  if(Test-Path -LiteralPath $recovery){$script:gamingSessionStatus.Text='A saved gaming-session recovery record exists. Restore it before starting another session.';$script:gamingSessionRecover.Enabled=$true}
  else{$script:gamingSessionStatus.Text='Ready. Choose an existing plan or keep the current plan.';$script:gamingSessionRecover.Enabled=$false}
}
function StartGamingSession {
  if($script:gamingSessionActive){[Windows.Forms.MessageBox]::Show('A gaming session is already active.','Gaming Session')|Out-Null;return}
  $recovery=GetGamingSessionRecoveryPath
  if(Test-Path -LiteralPath $recovery){[Windows.Forms.MessageBox]::Show('A previous session recovery record exists. Restore it first.','Gaming Session')|Out-Null;return}
  try{
    $original=GetActivePowerPlan
    $selectedIndex=$script:gamingSessionPlan.SelectedIndex
    $target=$null
    if($selectedIndex -gt 0 -and ($selectedIndex-1) -lt $script:gamingSessionPlans.Count){$target=$script:gamingSessionPlans[$selectedIndex-1]}
    if($target -and $target.Guid -eq $original.Guid){$target=$null}
    $targetText=if($target){"switch to '$($target.Name)'"}else{'keep the current Windows power plan'}
    $message="Start a gaming session and $targetText? The original plan will be saved first and can be restored when the session ends. No processes or security settings will be changed."
    if([Windows.Forms.MessageBox]::Show($message,'Start Gaming Session',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question) -ne [Windows.Forms.DialogResult]::Yes){return}
    $record=[pscustomobject]@{PreviousGuid=$original.Guid;PreviousName=$original.Name;TargetGuid=if($target){$target.Guid}else{$original.Guid};TargetName=if($target){$target.Name}else{$original.Name};StartedAt=(Get-Date).ToString('o')}
    $record|ConvertTo-Json -Depth 4|Set-Content -LiteralPath $recovery -Encoding UTF8
    if($target){
      & powercfg.exe /setactive $target.Guid
      if($LASTEXITCODE -ne 0){throw "Windows rejected the selected power plan (exit code $LASTEXITCODE). The recovery record was retained."}
      $verified=@(GetPowerPlanEntries|Where-Object {$_.Active -and $_.Guid -eq $target.Guid})
      if($verified.Count -ne 1){throw 'Windows did not verify the selected power plan. The recovery record was retained.'}
    }
    $script:gamingSessionActive=$true
    $script:gamingSessionStatus.Text="Session active since $($record.StartedAt). Original plan: $($original.Name)."
    $script:gamingSessionStart.Enabled=$false;$script:gamingSessionEnd.Enabled=$true;$script:gamingSessionRecover.Enabled=$false
    Log "Gaming session started. Active plan: $($record.TargetName); saved original: $($original.Name)."
    RefreshPowerPlans
  }catch{
    $script:gamingSessionStatus.Text="Could not start session: $($_.Exception.Message)"
    Log "Gaming session start failed: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Gaming Session failed')|Out-Null
  }
}
function RestoreGamingSession([bool]$quiet=$false) {
  $recovery=GetGamingSessionRecoveryPath
  if(-not (Test-Path -LiteralPath $recovery)){
    if(-not $quiet){[Windows.Forms.MessageBox]::Show('No saved gaming session needs recovery.','Gaming Session')|Out-Null}
    return
  }
  try{
    $record=Get-Content -LiteralPath $recovery -Raw|ConvertFrom-Json
    try{$previousGuid=[guid]::Parse([string]$record.PreviousGuid)}catch{throw 'The saved original power-plan identifier is invalid; recovery was blocked.'}
    $available=@(GetPowerPlanEntries)
    $match=@($available|Where-Object {$_.Guid -eq $previousGuid.ToString()})
    if($match.Count -ne 1){throw 'The original power plan is no longer installed. The recovery record was kept.'}
    if(-not $quiet -and [Windows.Forms.MessageBox]::Show("End the gaming session and restore '$($record.PreviousName)'?",'End Gaming Session',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question) -ne [Windows.Forms.DialogResult]::Yes){return}
    & powercfg.exe /setactive $previousGuid.ToString()
    if($LASTEXITCODE -ne 0){throw "Windows rejected the restore operation (exit code $LASTEXITCODE). The recovery record was kept."}
    $verified=@(GetPowerPlanEntries|Where-Object {$_.Active -and $_.Guid -eq $previousGuid.ToString()})
    if($verified.Count -ne 1){throw 'Windows did not verify the restored original plan. The recovery record was kept.'}
    Remove-Item -LiteralPath $recovery -Force
    $script:gamingSessionActive=$false
    $script:gamingSessionStatus.Text="Session ended. Restored '$($record.PreviousName)'."
    $script:gamingSessionStart.Enabled=$true;$script:gamingSessionEnd.Enabled=$false;$script:gamingSessionRecover.Enabled=$false
    Log "Gaming session ended; restored and verified original plan $($record.PreviousName)."
    RefreshPowerPlans
  }catch{
    $script:gamingSessionStatus.Text="Restore incomplete: $($_.Exception.Message)"
    Log "Gaming session restore failed: $($_.Exception.Message)"
    if(-not $quiet){[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Gaming Session restore failed')|Out-Null}
  }
}

function GetDeviceDriverReport {
  $signedDrivers=@{}
  try{foreach($driver in @(Get-CimInstance Win32_PnPSignedDriver -ErrorAction Stop)){if($driver.DeviceID){$signedDrivers[$driver.DeviceID.ToUpperInvariant()]=$driver}}}
  catch{Log "Signed driver inventory unavailable: $($_.Exception.Message)"}
  $devices=@()
  try{
    foreach($device in @(Get-CimInstance Win32_PnPEntity -ErrorAction Stop)){
      $driver=$null
      if($device.PNPDeviceID){$key=$device.PNPDeviceID.ToUpperInvariant();if($signedDrivers.ContainsKey($key)){$driver=$signedDrivers[$key]}}
      $errorCode=$device.ConfigManagerErrorCode
      $status=if($null -eq $errorCode){'Not reported'}elseif([int]$errorCode -eq 0){'OK'}else{"Problem code $errorCode"}
      $driverDate='Not reported'
      if($driver -and $driver.DriverDate){try{$driverDate=([Management.ManagementDateTimeConverter]::ToDateTime([string]$driver.DriverDate)).ToString('yyyy-MM-dd')}catch{$driverDate=[string]$driver.DriverDate}}
      $devices+=,[pscustomobject]@{Name=$device.Name;Class=$device.PNPClass;Manufacturer=$device.Manufacturer;Status=$status;ProblemCode=$errorCode;DriverProvider=if($driver){$driver.DriverProviderName}else{'Not reported'};DriverVersion=if($driver){$driver.DriverVersion}else{'Not reported'};DriverDate=$driverDate;DriverINF=if($driver){$driver.InfName}else{'Not reported'};DriverSigned=if($driver){$driver.IsSigned}else{$null};DeviceInstanceId=$device.PNPDeviceID}
    }
  }catch{Log "Plug-and-play device inventory failed: $($_.Exception.Message)"}
  $problemDevices=@($devices|Where-Object {$null -ne $_.ProblemCode -and [int]$_.ProblemCode -ne 0})
  $unsigned=@($devices|Where-Object {$null -ne $_.DriverSigned -and -not [bool]$_.DriverSigned})
  [pscustomobject]@{
    Collected=(Get-Date).ToString('o');DeviceCount=$devices.Count;ProblemDeviceCount=$problemDevices.Count;DevicesWithReportedUnsignedDriver=$unsigned.Count
    ProblemDevices=$problemDevices;Devices=$devices
    Guidance=@('A missing driver date or provider does not prove that a driver is outdated.','Compare driver versions with the exact PC or component manufacturer support page and the exact Windows version.','Prefer the computer manufacturer driver package for laptops; OEM packages may include platform-specific power, audio, touchpad and hotkey support.','Use Windows Update optional driver updates only after reviewing the device name, provider and version.','Create a restore point and keep the current installer or recovery option before manually replacing a driver.','Do not use third-party driver-updater utilities, force an incompatible INF, or uninstall a working driver just because its date looks old.')
    Limitations='This is a Windows Plug-and-Play inventory, not a complete driver-age or compatibility verdict. Problem codes and signature data depend on Windows providers. No drivers are downloaded, installed, removed, or modified.'
  }
}
function RefreshDeviceDriverReport {
  try{$report=GetDeviceDriverReport;$script:deviceOutput.Text=$report|ConvertTo-Json -Depth 6;$script:deviceStatus.Text=('Scanned {0} devices; {1} reported problem codes; {2} reported unsigned drivers. {3}' -f $report.DeviceCount,$report.ProblemDeviceCount,$report.DevicesWithReportedUnsignedDriver,$report.Collected);Log 'Read-only Plug-and-Play and signed-driver inventory refreshed.'}
  catch{$script:deviceOutput.Text="Device scan failed: $($_.Exception.Message)";$script:deviceStatus.Text='Scan failed';Log "Device scan failed: $($_.Exception.Message)"}
}
function OpenDeviceManager {
  try{Start-Process -FilePath 'devmgmt.msc' -ErrorAction Stop|Out-Null;Log 'Opened Windows Device Manager.'}
  catch{Log "Could not open Device Manager: $($_.Exception.Message)";[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Device Manager')|Out-Null}
}

function GetGraphicsCompatibility {
  $adapter=Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue|Where-Object {$_.Name -match 'Intel|UHD'}|Select-Object -First 1
  if(-not $adapter){return [pscustomobject]@{Detected=$false;Summary='No Intel/UHD graphics adapter was identified by Windows.';Recommendations=@('Refresh the driver inventory after checking Device Manager.','Do not install a driver package unless it matches the exact computer model and Windows version.');Driver=$null}}
  $signed=$null
  if($adapter.PNPDeviceID){try{$signed=Get-CimInstance Win32_PnPSignedDriver -ErrorAction Stop|Where-Object {$_.DeviceID -eq $adapter.PNPDeviceID}|Select-Object -First 1}catch{Log "Graphics signed-driver lookup failed: $($_.Exception.Message)"}}
  $dx='Not reported'
  try{$dx=(Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\DirectX' -Name Version -ErrorAction Stop).Version}catch{}
  $errorCode=$adapter.ConfigManagerErrorCode
  $health=if($null -eq $errorCode){'Not reported'}elseif([int]$errorCode -eq 0){'Windows reports no device-manager error'}else{"Device Manager error code $errorCode"}
  $isUhd620=$adapter.Name -match 'UHD Graphics 620'
  $recommendations=@()
  if($isUhd620){
    $recommendations+=@('Start demanding games at 1280×720 with Low graphics; raise resolution or quality one setting at a time.','Reduce shadows, ambient occlusion, reflections and anti-aliasing before lowering texture quality.','Use an in-game frame-rate cap when frame pacing is uneven; avoid forcing global driver overrides.','Close unnecessary browser tabs and overlays before a game; keep adequate free system memory.','Use the laptop on AC power for sustained gaming and compare results under the same Windows power mode.')
  }else{
    $recommendations+=@('Use the game graphics preset as the starting point, then adjust one setting at a time.','Prefer in-game resolution, frame-rate and quality controls over undocumented registry tweaks.','Do not treat the Windows AdapterRAM value as dedicated VRAM on integrated graphics.')
  }
  if($signed -and -not $signed.IsSigned){$recommendations+= 'Windows does not report this graphics driver as signed; verify the source before installing updates.'}
  if($null -ne $errorCode -and [int]$errorCode -ne 0){$recommendations+= 'Investigate the adapter status in Device Manager before applying performance tweaks.'}
  [pscustomobject]@{
    Detected=$true
    Adapter=$adapter.Name
    DriverVersion=$adapter.DriverVersion
    DriverDate=$adapter.DriverDate
    DriverProvider=if($signed){$signed.DriverProviderName}else{'Not reported'}
    DriverINF=if($signed){$signed.InfName}else{'Not reported'}
    DriverSigned=if($signed){$signed.IsSigned}else{$null}
    DeviceManagerStatus=$health
    DirectXRuntimeVersion=$dx
    CurrentDisplayMode=$adapter.VideoModeDescription
    CurrentRefreshRate=$adapter.CurrentRefreshRate
    AdapterRAMBytes=$adapter.AdapterRAM
    AdapterRAMWarning='Windows-reported adapter memory is not a safe shared-memory limit or a dedicated VRAM measurement.'
    FeatureLevelStatus='Not queried: this inventory does not claim Direct3D feature-level support.'
    Recommendations=$recommendations
  }
}
function RefreshGraphicsCompatibility {
  try{$result=GetGraphicsCompatibility;$script:gpuOutput.Text=$result|ConvertTo-Json -Depth 5;Log 'Read-only graphics compatibility report refreshed.'}
  catch{$script:gpuOutput.Text="Graphics compatibility scan failed: $($_.Exception.Message)";Log "Graphics compatibility scan failed: $($_.Exception.Message)"}
}
function Diagnose {
  try{
    $script:report = Inventory
    $script:diag.Text = $script:report | ConvertTo-Json -Depth 7
    Log 'Read-only hardware, memory, storage, battery and graphics inventory completed.'
  }catch{
    $script:diag.Text = "Diagnostic collection failed: $($_.Exception.Message)"
    Log "Diagnostic collection failed: $($_.Exception.Message)"
  }
}
function ExportReport {
  $p = Join-Path $Root ("diagnostics-{0}.json" -f (Get-Date -Format yyyyMMdd-HHmmss))
  (Inventory | ConvertTo-Json -Depth 7) | Set-Content -LiteralPath $p -Encoding UTF8
  Log "Exported diagnostic report: $p"
  [Windows.Forms.MessageBox]::Show("Saved to $p",'UHD 620 Overdrive') | Out-Null
}

function CompareBenchmark($current) {
  $baselinePath=Join-Path $Root 'benchmark-baseline.json'
  if(-not (Test-Path -LiteralPath $baselinePath)){return 'No saved baseline yet. Run a benchmark, then choose Save baseline.'}
  try{$baseline=Get-Content -LiteralPath $baselinePath -Raw|ConvertFrom-Json}catch{return 'Saved benchmark baseline could not be read.'}
  $cpuChange=$null;$memoryChange=$null
  if([double]$baseline.CpuOpsPerSecond -gt 0){$cpuChange=[math]::Round(100*($current.CpuOpsPerSecond-$baseline.CpuOpsPerSecond)/$baseline.CpuOpsPerSecond,1)}
  if([double]$baseline.MemoryMBPerSecond -gt 0){$memoryChange=[math]::Round(100*($current.MemoryMBPerSecond-$baseline.MemoryMBPerSecond)/$baseline.MemoryMBPerSecond,1)}
  $cpuText=if($null -ne $cpuChange){"{0:+0.0;-0.0;0.0}% vs baseline" -f $cpuChange}else{'Unavailable'}
  $memoryText=if($null -ne $memoryChange){"{0:+0.0;-0.0;0.0}% vs baseline" -f $memoryChange}else{'Unavailable'}
  "CPU throughput: $cpuText$([Environment]::NewLine)Memory copy throughput: $memoryText$([Environment]::NewLine)Baseline saved: $($baseline.Collected)"
}
function RunBenchmark {
  try{
    $cpuIterations=150000
    $cpuSum=0.0
    $cpuWatch=[Diagnostics.Stopwatch]::StartNew()
    for($i=1;$i -le $cpuIterations;$i++){$cpuSum += [math]::Sqrt($i)}
    $cpuWatch.Stop()
    $cpuSeconds=[math]::Max($cpuWatch.Elapsed.TotalSeconds,0.000001)
    $cpuOps=[math]::Round($cpuIterations/$cpuSeconds,0)

    $bufferSize=4MB
    $passes=8
    $source=New-Object 'byte[]' $bufferSize
    $destination=New-Object 'byte[]' $bufferSize
    $source[0]=37
    $source[$bufferSize-1]=91
    $memoryWatch=[Diagnostics.Stopwatch]::StartNew()
    for($pass=0;$pass -lt $passes;$pass++){[Array]::Copy($source,$destination,$bufferSize)}
    $memoryWatch.Stop()
    $memorySeconds=[math]::Max($memoryWatch.Elapsed.TotalSeconds,0.000001)
    $memoryMB=[math]::Round(($bufferSize*$passes/1MB)/$memorySeconds,1)
    $result=[pscustomobject]@{
      Collected=(Get-Date).ToString('o')
      CpuIterations=$cpuIterations
      CpuElapsedMs=[math]::Round($cpuWatch.Elapsed.TotalMilliseconds,2)
      CpuOpsPerSecond=$cpuOps
      CpuChecksum=[math]::Round($cpuSum,2)
      MemoryBufferMB=4
      MemoryCopyPasses=$passes
      MemoryElapsedMs=[math]::Round($memoryWatch.Elapsed.TotalMilliseconds,2)
      MemoryMBPerSecond=$memoryMB
      Scope='Short synthetic PowerShell CPU and memory-copy tests; not a game benchmark, GPU benchmark, or hardware stress test.'
    }
    $script:lastBenchmark=$result
    $history=Join-Path $Root 'benchmark-history.jsonl'
    ($result|ConvertTo-Json -Compress -Depth 4)|Add-Content -LiteralPath $history -Encoding UTF8
    $comparison=CompareBenchmark $result
    if($script:benchmarkOutput){
      $script:benchmarkOutput.Text=(@(
        'SYNTHETIC PERFORMANCE CHECK'
        "Collected: $($result.Collected)"
        "CPU: $($result.CpuOpsPerSecond) iterations/sec ($($result.CpuElapsedMs) ms)"
        "Memory copy: $($result.MemoryMBPerSecond) MB/sec ($($result.MemoryElapsedMs) ms)"
        ''
        $comparison
        ''
        $result.Scope
      ) -join [Environment]::NewLine)
    }
    Log "Benchmark completed: CPU=$cpuOps ops/sec; memory=$memoryMB MB/sec."
  }catch{
    Log "Benchmark failed: $($_.Exception.Message)"
    if($script:benchmarkOutput){$script:benchmarkOutput.Text="Benchmark failed: $($_.Exception.Message)"}
  }
}
function SaveBenchmarkBaseline {
  if(-not $script:lastBenchmark){
    [Windows.Forms.MessageBox]::Show('Run a benchmark before saving a baseline.','Benchmark')|Out-Null
    return
  }
  $answer=[Windows.Forms.MessageBox]::Show('Save the latest benchmark as this computer''s comparison baseline? Run later tests under similar power and background-load conditions.','Save baseline',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question)
  if($answer -ne [Windows.Forms.DialogResult]::Yes){return}
  $path=Join-Path $Root 'benchmark-baseline.json'
  $script:lastBenchmark|ConvertTo-Json -Depth 4|Set-Content -LiteralPath $path -Encoding UTF8
  Log "Saved benchmark baseline: $path"
  if($script:benchmarkOutput){$script:benchmarkOutput.AppendText([Environment]::NewLine+'Baseline saved.')}
}

function Test-IsAdministrator {
  try{$identity=[Security.Principal.WindowsIdentity]::GetCurrent();$principal=New-Object Security.Principal.WindowsPrincipal($identity);return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)}catch{return $false}
}

function SetDwordReversible([string]$path,[string]$name,[int]$value) {
  if($path -like 'HKLM:*' -and -not (Test-IsAdministrator)){throw 'Administrator permission is required to change this machine-wide setting. Close the app and run it as administrator, then retry.'}
  $old=$null; $kind=$null; $existed=Test-Path -LiteralPath $path
  if($existed){
    try{$k=Get-Item -LiteralPath $path;if($k.GetValueNames() -contains $name){$old=$k.GetValue($name,$null,'DoNotExpandEnvironmentNames');$kind=$k.GetValueKind($name).ToString()}}catch{}
  }
  $backup=Join-Path $Backup ("reg-{0}.json" -f [guid]::NewGuid().ToString())
  [pscustomobject]@{Path=$path;Name=$name;KeyExisted=$existed;ValueExisted=($null -ne $kind);Value=$old;Kind=$kind} |
    ConvertTo-Json | Set-Content -LiteralPath $backup -Encoding UTF8
  if(-not $existed){New-Item -Path $path -Force | Out-Null}
  New-ItemProperty -LiteralPath $path -Name $name -PropertyType DWord -Value $value -Force | Out-Null
  Log "Changed $path [$name]=$value; backup=$backup"
}

function RefreshBackupList {
  if(-not $script:backupList){return}
  $script:backupList.Items.Clear()
  $files=Get-ChildItem -LiteralPath $Backup -Filter 'reg-*.json' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending
  foreach($file in $files){
    try{
      $data=Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json
      $label="{0}  |  {1}  |  {2}" -f $file.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'),$data.Name,$data.Path
      $script:backupList.Items.Add([pscustomobject]@{Label=$label;Path=$file.FullName}) | Out-Null
    }catch{Log "Skipped unreadable backup $($file.Name): $($_.Exception.Message)"}
  }
  $script:backupList.DisplayMember='Label'
}
function RestoreSelectedBackup {
  $selected=$script:backupList.SelectedItem
  if(-not $selected){[Windows.Forms.MessageBox]::Show('Select a backup entry first.','Restore backup')|Out-Null;return}
  try{
    $data=Get-Content -LiteralPath $selected.Path -Raw | ConvertFrom-Json
    $allowedUserPath=([string]$data.Path -match '^HKCU:\\Software\\')
    $allowedMachinePath=([string]$data.Path -match '^HKLM:\\Software\\Microsoft\\Windows\\CurrentVersion\\Policies\\Paint
    $description="Restore [$($data.Name)] in $($data.Path)?"
    if($data.ValueExisted){$description += [Environment]::NewLine + "Previous value: $($data.Value) ($($data.Kind))"}
    else{$description += [Environment]::NewLine + 'The value did not exist before optimization and will be removed.'}
    $answer=[Windows.Forms.MessageBox]::Show($description + [Environment]::NewLine + [Environment]::NewLine + 'This restores only the selected entry.','Confirm restore',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning)
    if($answer -ne [Windows.Forms.DialogResult]::Yes){return}
    if([bool]$data.ValueExisted){
      if(-not (Test-Path -LiteralPath $data.Path)){New-Item -Path $data.Path -Force | Out-Null}
      $kind=[string]$data.Kind
      if($kind -notin @('String','ExpandString','Binary','DWord','MultiString','QWord')){
        throw "Unsupported saved registry type: $kind"
      }
      if(Test-Path -LiteralPath $data.Path){
        Remove-ItemProperty -LiteralPath $data.Path -Name $data.Name -ErrorAction SilentlyContinue
      }
      $restoreValue=$data.Value
      if($kind -eq 'Binary'){$restoreValue=[byte[]]$data.Value}
      if($kind -eq 'MultiString'){$restoreValue=[string[]]$data.Value}
      New-ItemProperty -LiteralPath $data.Path -Name $data.Name -PropertyType $kind -Value $restoreValue -Force | Out-Null
    }else{
      if(Test-Path -LiteralPath $data.Path){
        Remove-ItemProperty -LiteralPath $data.Path -Name $data.Name -ErrorAction SilentlyContinue
        if(-not [bool]$data.KeyExisted){
          $key=Get-Item -LiteralPath $data.Path
          if($key.GetValueNames().Count -eq 0 -and $key.GetSubKeyNames().Count -eq 0){
            Remove-Item -LiteralPath $data.Path -Force
          }
        }
      }
    }
    Log "Restored $($data.Path) [$($data.Name)] from $([IO.Path]::GetFileName($selected.Path))."
    [Windows.Forms.MessageBox]::Show('Selected setting restored. A sign-out or restart may be needed.','Restore complete')|Out-Null
    RefreshBackupList
  }catch{
    Log "Restore failed: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show("Restore failed:" + [Environment]::NewLine + $_.Exception.Message,'Restore error',[Windows.Forms.MessageBoxButtons]::OK,[Windows.Forms.MessageBoxIcon]::Error)|Out-Null
  }
}


function GetProcessSafetyClass([string]$name,[string]$path,[int]$processId,[int]$sessionId) {
  $n=$name.ToLowerInvariant();$p=([string]$path).ToLowerInvariant()
  if($processId -le 4 -or $n -in @('system','registry','secure system','memory compression','idle')){return [pscustomobject]@{Class='Protected system';Guidance='Do not close';CanClose=$false}}
  if($p -match '\\windows\\(system32|syswow64|winsxs)\\' -or $n -in @('csrss','wininit','winlogon','services','lsass','smss','svchost','dwm','fontdrvhost','sihost','explorer','audiodg','spoolsv')){return [pscustomobject]@{Class='Windows component';Guidance='Keep running; do not terminate';CanClose=$false}}
  if($sessionId -eq 0){return [pscustomobject]@{Class='Background / service session';Guidance='Do not close from this tool; identify its owner first';CanClose=$false}}
  if($p -match '\\program files( \(x86\))?\\|\\users\\'){return [pscustomobject]@{Class='User application';Guidance='Close normally from the application when you recognize it';CanClose=$true}}
  return [pscustomobject]@{Class='Unverified process';Guidance='Identify publisher and purpose before closing';CanClose=$false}
}
function GetProcessResourceSnapshot {
  $items=New-Object System.Collections.Generic.List[object]
  foreach($proc in @(Get-Process -ErrorAction SilentlyContinue)){
    try{
      $path='';$company='';$product='';$fileVersion=''
      try{$path=$proc.Path;if($path -and (Test-Path -LiteralPath $path -PathType Leaf)){$vi=(Get-Item -LiteralPath $path -ErrorAction Stop).VersionInfo;$company=[string]$vi.CompanyName;$product=[string]$vi.ProductName;$fileVersion=[string]$vi.FileVersion}}catch{}
      $cpuSeconds=$null;try{if($proc.CPU -ge 0){$cpuSeconds=[Math]::Round([double]$proc.CPU,1)}}catch{}
      $workingSetMB=[Math]::Round($proc.WorkingSet64/1MB,1)
      $privateMB=$null;try{$privateMB=[Math]::Round($proc.PrivateMemorySize64/1MB,1)}catch{}
      $classification=GetProcessSafetyClass -name $proc.ProcessName -path $path -processId $proc.Id -sessionId $proc.SessionId
      $items.Add([pscustomobject]@{Name=$proc.ProcessName;PID=$proc.Id;SessionId=$proc.SessionId;WorkingSetMB=$workingSetMB;PrivateMemoryMB=$privateMB;TotalCpuSeconds=$cpuSeconds;Threads=$proc.Threads.Count;Handles=$proc.HandleCount;Company=$company;Product=$product;Version=$fileVersion;Path=$path;Class=$classification.Class;Guidance=$classification.Guidance;CanCloseNormally=$classification.CanClose})
    }catch{}
  }
  return @($items.ToArray()|Sort-Object WorkingSetMB -Descending)
}
function ShowProcessResourceAnalyzer {
  $dialog=New-Object Windows.Forms.Form;$dialog.Text='Background process analyzer — read-only'
  $dialog.Size=New-Object Drawing.Size(1040,650);$dialog.StartPosition='CenterParent'
  $dialog.BackColor=[Drawing.Color]::FromArgb(29,35,45);$dialog.ForeColor=[Drawing.Color]::Gainsboro
  $intro=New-Object Windows.Forms.Label
  $intro.Text='Sorted by working-set RAM. CPU seconds are lifetime totals, not live CPU percentage. Protected Windows/service processes are never offered for termination.'
  $intro.Location='15,12';$intro.Size='990,40';$dialog.Controls.Add($intro)
  $refresh=New-Object Windows.Forms.Button;$refresh.Text='Refresh process list';$refresh.Location='15,58';$refresh.Size='180,32';$dialog.Controls.Add($refresh)
  $list=New-Object Windows.Forms.ListView;$list.Location='15,100';$list.Size='990,430';$list.View='Details';$list.FullRowSelect=$true;$list.GridLines=$true;$list.Anchor='Top,Bottom,Left,Right'
  foreach($col in @(@('Process',125),@('PID',60),@('RAM MB',80),@('Private MB',85),@('CPU sec total',95),@('Threads',65),@('Class',145),@('Guidance',300))){[void]$list.Columns.Add($col[0],[int]$col[1])}
  $dialog.Controls.Add($list)
  $detail=New-Object Windows.Forms.TextBox;$detail.Location='15,540';$detail.Size='990,45';$detail.Multiline=$true;$detail.ReadOnly=$true;$detail.ScrollBars='Vertical';$detail.Anchor='Bottom,Left,Right';$dialog.Controls.Add($detail)
  $close=New-Object Windows.Forms.Button;$close.Text='Close';$close.Location='870,590';$close.Size='135,32';$close.Anchor='Bottom,Right';$dialog.Controls.Add($close)
  $load={
    $list.BeginUpdate();$list.Items.Clear()
    foreach($item in @(GetProcessResourceSnapshot)){
      $cpu=if($null -ne $item.TotalCpuSeconds){[string]$item.TotalCpuSeconds}else{'N/A'}
      $priv=if($null -ne $item.PrivateMemoryMB){[string]$item.PrivateMemoryMB}else{'N/A'}
      $row=New-Object Windows.Forms.ListViewItem([string]$item.Name)
      foreach($v in @([string]$item.PID,[string]$item.WorkingSetMB,$priv,$cpu,[string]$item.Threads,[string]$item.Class,[string]$item.Guidance)){[void]$row.SubItems.Add($v)}
      $row.Tag=$item
      if(-not $item.CanCloseNormally){$row.ForeColor=[Drawing.Color]::DarkGray}
      [void]$list.Items.Add($row)
    }
    $list.EndUpdate()
  }
  $refresh.Add_Click($load)
  $list.Add_SelectedIndexChanged({if($list.SelectedItems.Count -gt 0){$v=$list.SelectedItems[0].Tag;$nl=[Environment]::NewLine;$detail.Text=('Publisher: '+$v.Company+' | Product: '+$v.Product+' | Version: '+$v.Version+$nl+'Path: '+$v.Path+$nl+'Session: '+$v.SessionId+' | Handles: '+$v.Handles+' | Private memory: '+$v.PrivateMemoryMB+' MB')}})
  $close.Add_Click({$dialog.Close()});&$load;[void]$dialog.ShowDialog($f)
}

function GetStartupEntries {
  $items=New-Object System.Collections.Generic.List[object]
  $userRun='HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
  $machineRun='HKLM:\Software\Microsoft\Windows\CurrentVersion\Run'
  foreach($path in @($userRun,$machineRun)){
    if(Test-Path -LiteralPath $path){
      $key=Get-Item -LiteralPath $path
      foreach($name in $key.GetValueNames()){
        try{
          $kind=$key.GetValueKind($name).ToString()
          $value=$key.GetValue($name,$null,'DoNotExpandEnvironmentNames')
          $scope=if($path -eq $userRun){'Current user - manageable'}else{'All users - view only'}
          $items.Add([pscustomobject]@{Name=$name;Command=[string]$value;Path=$path;Kind=$kind;Scope=$scope;CanManage=($path -eq $userRun)})
        }catch{Log "Could not inspect startup value $name : $($_.Exception.Message)"}
      }
    }
  }
  foreach($folder in @([Environment]::GetFolderPath('Startup'),[Environment]::GetFolderPath('CommonStartup'))){
    if(Test-Path -LiteralPath $folder){
      foreach($file in (Get-ChildItem -LiteralPath $folder -File -ErrorAction SilentlyContinue)){
        $scope=if($folder -eq [Environment]::GetFolderPath('Startup')){'Current user startup folder - view only'}else{'All users startup folder - view only'}
        $items.Add([pscustomobject]@{Name=$file.Name;Command=$file.FullName;Path=$folder;Kind='File';Scope=$scope;CanManage=$false})
      }
    }
  }
  return $items
}
function GetStartupImpactAnalysis {
  $entries=@(GetStartupEntries)
  $results=New-Object System.Collections.Generic.List[object]
  foreach($entry in $entries){
    $raw=[string]$entry.Command;$expanded=[Environment]::ExpandEnvironmentVariables($raw);$exe=$null
    if($expanded -match '^\s*"([^"]+\.exe)"'){$exe=$matches[1]}
    elseif($expanded -match '^\s*(.+?\.exe)(?:\s|$)'){$exe=$matches[1].Trim('"')}
    elseif($entry.Kind -eq 'File'){$exe=$expanded}
    $exists=$false;$publisher='Not identified';$product='';$version='';$signature='Not checked';$category='Unknown';$risk='Review manually'
    if($exe -and (Test-Path -LiteralPath $exe -PathType Leaf)){
      $exists=$true
      try{$file=Get-Item -LiteralPath $exe -ErrorAction Stop;$product=[string]$file.VersionInfo.ProductName;$version=[string]$file.VersionInfo.FileVersion;$publisher=[string]$file.VersionInfo.CompanyName
        $sig=Get-AuthenticodeSignature -FilePath $exe -ErrorAction SilentlyContinue
        if($sig){$signature=[string]$sig.Status;if($sig.SignerCertificate -and $sig.SignerCertificate.Subject){$publisher=$sig.SignerCertificate.Subject}}
      }catch{}
    }elseif($exe){$category='Missing target';$risk='Check stale path before deciding'}
    $identity=($entry.Name+' '+$raw+' '+$product+' '+$publisher)
    if($identity -match '(?i)defender|securityhealth|antimalware|windows security'){$category='Windows security';$risk='Keep enabled'}
    elseif($identity -match '(?i)intel|graphics|igfx|audio|realtek|touchpad|synaptics|hotkey|oem|firmware'){$category='Hardware / driver utility';$risk='Usually keep; verify device dependency'}
    elseif($identity -match '(?i)onedrive|cloud|sync|backup'){$category='Sync / backup';$risk='Keep if you rely on automatic sync or backup'}
    elseif($identity -match '(?i)update|updater|scheduler|helper'){$category='Updater / helper';$risk='Review update and maintenance purpose'}
    elseif($identity -match '(?i)teams|discord|steam|epic|spotify|adobe|zoom|skype|launcher'){$category='User application';$risk='Optional if you do not need it at sign-in'}
    if(-not $exists -and $exe){$risk='Stale or unavailable target; investigate before changing'}
    if(-not $exe){$risk='Command format not resolved; review manually'}
    $results.Add([pscustomobject]@{Name=$entry.Name;Scope=$entry.Scope;Command=$raw;Executable=$exe;TargetExists=$exists;Publisher=$publisher;Product=$product;Version=$version;Signature=$signature;Category=$category;Guidance=$risk;CanManage=$entry.CanManage})
  }
  return @($results.ToArray())
}
function ShowStartupImpactAnalyzer {
  $dialog=New-Object Windows.Forms.Form;$dialog.Text='Startup impact analyzer — read-only review'
  $dialog.Size=New-Object Drawing.Size(900,590);$dialog.StartPosition='CenterParent'
  $dialog.BackColor=[Drawing.Color]::FromArgb(29,35,45);$dialog.ForeColor=[Drawing.Color]::Gainsboro
  $intro=New-Object Windows.Forms.Label
  $intro.Text='Inspects startup targets, file metadata, publisher/signature where available, and likely purpose. Does not measure boot-time delay or per-app resource impact.'
  $intro.Location='15,12';$intro.Size='850,42';$dialog.Controls.Add($intro)
  $list=New-Object Windows.Forms.ListView;$list.Location='15,62';$list.Size='850,410'
  $list.View='Details';$list.FullRowSelect=$true;$list.GridLines=$true;$list.Anchor='Top,Bottom,Left,Right'
  foreach($col in @(@('Name',115),@('Scope',125),@('Category',115),@('Publisher',145),@('Target',120),@('Guidance',205))){[void]$list.Columns.Add($col[0],[int]$col[1])}
  $dialog.Controls.Add($list)
  $detail=New-Object Windows.Forms.TextBox;$detail.Location='15,480';$detail.Size='850,45';$detail.Multiline=$true;$detail.ReadOnly=$true;$detail.ScrollBars='Vertical';$detail.Anchor='Bottom,Left,Right';$dialog.Controls.Add($detail)
  $close=New-Object Windows.Forms.Button;$close.Text='Close';$close.Location='730,530';$close.Size='135,32';$close.Anchor='Bottom,Right';$dialog.Controls.Add($close)
  foreach($item in @(GetStartupImpactAnalysis)){
    $target=if($item.TargetExists){'Found'}elseif($item.Executable){'Missing'}else{'Unknown'}
    $row=New-Object Windows.Forms.ListViewItem([string]$item.Name)
    [void]$row.SubItems.Add([string]$item.Scope);[void]$row.SubItems.Add([string]$item.Category);[void]$row.SubItems.Add([string]$item.Publisher);[void]$row.SubItems.Add($target);[void]$row.SubItems.Add([string]$item.Guidance)
    $row.Tag=$item;[void]$list.Items.Add($row)
  }
  $list.Add_SelectedIndexChanged({if($list.SelectedItems.Count -gt 0){$v=$list.SelectedItems[0].Tag;$nl=[Environment]::NewLine;$detail.Text=('Command: '+$v.Command+$nl+'Executable: '+$v.Executable+' | Version: '+$v.Version+' | Signature: '+$v.Signature+' | Manageable: '+$v.CanManage)}})
  $close.Add_Click({$dialog.Close()});[void]$dialog.ShowDialog($f)
}

function RefreshStartupList {
  if(-not $script:startupList){return}
  $script:startupList.Items.Clear()
  $script:startupEntries=@(GetStartupEntries)
  foreach($entry in $script:startupEntries){
    $label="[{0}] {1} — {2}" -f $entry.Scope,$entry.Name,$entry.Command
    [void]$script:startupList.Items.Add($label)
  }
  $script:disabledStartupList.Items.Clear()
  $files=Get-ChildItem -LiteralPath $script:DisabledStartup -Filter '*.json' -File -ErrorAction SilentlyContinue
  foreach($file in $files){
    try{$data=Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json;[void]$script:disabledStartupList.Items.Add([pscustomobject]@{Label=$data.Name;Path=$file.FullName})}catch{}
  }
  $script:disabledStartupList.DisplayMember='Label'
}
function DisableSelectedStartup {
  $index=$script:startupList.SelectedIndex
  if($index -lt 0 -or $index -ge $script:startupEntries.Count){return}
  $entry=$script:startupEntries[$index]
  if(-not $entry.CanManage){[Windows.Forms.MessageBox]::Show('This entry is machine-wide or in a startup folder. It is listed for visibility but is not changed by this tool.','View only')|Out-Null;return}
  $message="Disable this per-user startup entry?" + [Environment]::NewLine + [Environment]::NewLine + $entry.Name + [Environment]::NewLine + $entry.Command + [Environment]::NewLine + [Environment]::NewLine + 'A restorable backup will be saved first.'
  $answer=[Windows.Forms.MessageBox]::Show($message,'Disable startup item',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning)
  if($answer -ne [Windows.Forms.DialogResult]::Yes){return}
  try{
    $file=Join-Path $script:DisabledStartup ("startup-{0}.json" -f [guid]::NewGuid().ToString())
    [pscustomobject]@{Name=$entry.Name;Path=$entry.Path;Value=$entry.Command;Kind=$entry.Kind;DisabledAt=(Get-Date).ToString('o')} | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $file -Encoding UTF8
    Remove-ItemProperty -LiteralPath $entry.Path -Name $entry.Name -ErrorAction Stop
    Log "Disabled per-user startup entry '$($entry.Name)'; recovery=$file"
    RefreshStartupList
  }catch{
    Log "Startup disable failed: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Startup change failed')|Out-Null
  }
}
function EnableSelectedStartup {
  $selected=$script:disabledStartupList.SelectedItem
  if(-not $selected){return}
  try{
    $data=Get-Content -LiteralPath $selected.Path -Raw | ConvertFrom-Json
    if([string]$data.Path -ne 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'){throw 'The saved entry is not an approved per-user startup setting.'}
    $answer=[Windows.Forms.MessageBox]::Show("Re-enable '$($data.Name)' at sign-in?",'Enable startup item',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question)
    if($answer -ne [Windows.Forms.DialogResult]::Yes){return}
    if(-not (Test-Path -LiteralPath $data.Path)){New-Item -Path $data.Path -Force|Out-Null}
    elseif((Get-Item -LiteralPath $data.Path).GetValueNames() -contains [string]$data.Name){throw 'A startup entry with this name already exists. It was left unchanged to avoid overwriting it.'}
    $kind=[string]$data.Kind
    if($kind -notin @('String','ExpandString')){throw "Unsupported startup value type: $kind"}
    New-ItemProperty -LiteralPath $data.Path -Name ([string]$data.Name) -PropertyType $kind -Value ([string]$data.Value) -Force|Out-Null
    Remove-Item -LiteralPath $selected.Path -Force
    Log "Re-enabled per-user startup entry '$($data.Name)'."
    RefreshStartupList
  }catch{
    Log "Startup restore failed: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Startup restore failed')|Out-Null
  }
}

function GetScheduledTaskEntries {
  $items=New-Object System.Collections.Generic.List[object]
  try{$tasks=Get-ScheduledTask -ErrorAction Stop}catch{Log "Scheduled Tasks module unavailable: $($_.Exception.Message)";return $items}
  foreach($task in $tasks){
    $path=[string]$task.TaskPath
    $author=[string]$task.Author
    $isMicrosoft=($path -like '\Microsoft\*') -or ($author -match 'Microsoft')
    $enabled=[bool]$task.Settings.Enabled
    $scope=if($isMicrosoft){'Microsoft - view only'}else{'Third-party/custom task'}
    $items.Add([pscustomobject]@{Name=[string]$task.TaskName;Path=$path;Author=$author;Enabled=$enabled;Scope=$scope;CanManage=(-not $isMicrosoft)})
  }
  return $items
}
function RefreshTaskList {
  if(-not $script:taskList){return}
  $script:taskList.Items.Clear()
  $script:taskEntries=@(GetScheduledTaskEntries)
  foreach($entry in $script:taskEntries){
    $state=if($entry.Enabled){'Enabled'}else{'Disabled'}
    $label="[{0} | {1}] {2}{3}" -f $entry.Scope,$state,$entry.Path,$entry.Name
    [void]$script:taskList.Items.Add($label)
  }
  $script:taskRecoveryList.Items.Clear()
  $files=Get-ChildItem -LiteralPath $script:TaskRecovery -Filter '*.json' -File -ErrorAction SilentlyContinue
  foreach($file in $files){
    try{$data=Get-Content -LiteralPath $file.FullName -Raw|ConvertFrom-Json;[void]$script:taskRecoveryList.Items.Add([pscustomobject]@{Label=("$($data.TaskPath)$($data.TaskName) (restore prior state)");Path=$file.FullName})}catch{}
  }
  $script:taskRecoveryList.DisplayMember='Label'
}
function DisableSelectedTask {
  $index=$script:taskList.SelectedIndex
  if($index -lt 0 -or $index -ge $script:taskEntries.Count){return}
  $entry=$script:taskEntries[$index]
  if(-not $entry.CanManage){[Windows.Forms.MessageBox]::Show('Microsoft-authored or Microsoft-path tasks are view-only.','Protected task')|Out-Null;return}
  if(-not $entry.Enabled){[Windows.Forms.MessageBox]::Show('This task is already disabled.','No change needed')|Out-Null;return}
  $message="Disable this third-party/custom scheduled task?" + [Environment]::NewLine + [Environment]::NewLine + $entry.Path + $entry.Name + [Environment]::NewLine + "Author: " + $entry.Author + [Environment]::NewLine + [Environment]::NewLine + 'A recovery record will be saved first. This may stop an application from updating or running maintenance.'
  $answer=[Windows.Forms.MessageBox]::Show($message,'Disable scheduled task',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning)
  if($answer -ne [Windows.Forms.DialogResult]::Yes){return}
  try{
    $file=Join-Path $script:TaskRecovery ("task-{0}.json" -f [guid]::NewGuid().ToString())
    [pscustomobject]@{TaskName=$entry.Name;TaskPath=$entry.Path;Author=$entry.Author;WasEnabled=$entry.Enabled;RecordedAt=(Get-Date).ToString('o')} | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $file -Encoding UTF8
    Disable-ScheduledTask -TaskName $entry.Name -TaskPath $entry.Path -ErrorAction Stop|Out-Null
    Log "Disabled scheduled task $($entry.Path)$($entry.Name); recovery=$file"
    RefreshTaskList
  }catch{
    Log "Scheduled task disable failed: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Task change failed')|Out-Null
  }
}
function RestoreSelectedTask {
  $selected=$script:taskRecoveryList.SelectedItem
  if(-not $selected){return}
  try{
    $data=Get-Content -LiteralPath $selected.Path -Raw|ConvertFrom-Json
    if([bool]$data.WasEnabled -ne $true){throw 'This recovery record does not authorize enabling the task.'}
    if(([string]$data.TaskPath -like '\Microsoft\*') -or ([string]$data.Author -match 'Microsoft')){throw 'Microsoft-authored or Microsoft-path tasks are protected and cannot be restored through this manager.'}
    $message="Restore the task to its previous enabled state?" + [Environment]::NewLine + [Environment]::NewLine + [string]$data.TaskPath + [string]$data.TaskName
    $answer=[Windows.Forms.MessageBox]::Show($message,'Restore scheduled task',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question)
    if($answer -ne [Windows.Forms.DialogResult]::Yes){return}
    $task=Get-ScheduledTask -TaskName ([string]$data.TaskName) -TaskPath ([string]$data.TaskPath) -ErrorAction Stop
    if(-not $task){throw 'The original task no longer exists. It was not recreated.'}
    Enable-ScheduledTask -TaskName ([string]$data.TaskName) -TaskPath ([string]$data.TaskPath) -ErrorAction Stop|Out-Null
    Remove-Item -LiteralPath $selected.Path -Force
    Log "Restored scheduled task $($data.TaskPath)$($data.TaskName) to enabled state."
    RefreshTaskList
  }catch{
    Log "Scheduled task restore failed: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Task restore failed')|Out-Null
  }
}

function GetRegistrySettingStatus([string]$path,[string]$name) {
  try {
    if(-not (Test-Path -LiteralPath $path)){return 'Not configured'}
    $key=Get-Item -LiteralPath $path
    if($key.GetValueNames() -notcontains $name){return 'Not configured'}
    return [string]$key.GetValue($name)
  } catch { return 'Could not inspect' }
}
function ScanPrivacyFeatures {
  $items=New-Object System.Collections.Generic.List[object]
  $os=Get-CimInstance Win32_OperatingSystem
  $build=[int]$os.BuildNumber
  $items.Add([pscustomobject]@{Feature='Windows build';Status="$($os.Caption) | build $build";Detail='Read-only OS identification.'})
  $items.Add([pscustomobject]@{Feature='Advertising ID';Status=(GetRegistrySettingStatus 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled');Detail='Per-user preference. 0 usually means disabled; not configured means Windows default may apply.'})
  $items.Add([pscustomobject]@{Feature='Tailored experiences';Status=(GetRegistrySettingStatus 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy' 'TailoredExperiencesWithDiagnosticDataEnabled');Detail='Per-user preference. 0 usually means disabled; not configured means Windows default may apply.'})
  $items.Add([pscustomobject]@{Feature='Consumer content suggestions';Status=(GetRegistrySettingStatus 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SubscribedContent-338389Enabled');Detail='One content-suggestion preference only; this is not a complete telemetry switch.'})
  $items.Add([pscustomobject]@{Feature='Windows tips';Status=(GetRegistrySettingStatus 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SoftLandingEnabled');Detail='Per-user Windows tips and suggestion experience preference; availability varies by Windows build.'})
  $items.Add([pscustomobject]@{Feature='Suggested app installs';Status=(GetRegistrySettingStatus 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SilentInstalledAppsEnabled');Detail='Per-user preference related to silently installing suggested apps; does not uninstall existing apps.'})
  $items.Add([pscustomobject]@{Feature='Settings suggestions';Status=(GetRegistrySettingStatus 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'SystemPaneSuggestionsEnabled');Detail='Per-user Settings suggestions preference; exact surfaces vary by Windows version.'})
  $copilot='Package not detected'
  try {
    $pkg=Get-AppxPackage -Name '*Copilot*' -ErrorAction SilentlyContinue | Select-Object -First 1
    if($pkg){$copilot="Package detected: $($pkg.Name)"} 
  } catch {$copilot='Package query unavailable'}
  $items.Add([pscustomobject]@{Feature='Copilot app';Status=$copilot;Detail='Presence check only. Does not establish whether Copilot is enabled, signed in, or running.'})
  $widgets='Package not detected'
  try {
    $pkg=Get-AppxPackage -Name 'MicrosoftWindows.Client.WebExperience' -ErrorAction SilentlyContinue | Select-Object -First 1
    if($pkg){$widgets="Package detected: $($pkg.Name)"} 
  } catch {$widgets='Package query unavailable'}
  $items.Add([pscustomobject]@{Feature='Windows Web Experience / Widgets';Status=$widgets;Detail='Package presence check only; no package removal or task disabling.'})
  $npu='No NPU device name detected'
  try {
    $device=Get-CimInstance Win32_PnPEntity -ErrorAction Stop | Where-Object {$_.Name -match 'Neural Processing|NPU|AI Accelerator'} | Select-Object -First 1
    if($device){$npu="Possible NPU: $($device.Name)"}
  } catch {$npu='Device query unavailable'}
  $items.Add([pscustomobject]@{Feature='NPU / Recall hardware prerequisite';Status=$npu;Detail='Name-based hardware hint only. This does not determine Recall eligibility or feature state.'})
  $items.Add([pscustomobject]@{Feature='Recall';Status='Not changed or conclusively assessed';Detail='Eligibility depends on supported hardware, Windows edition/build, region, and rollout. This scan deliberately avoids guessing from a registry key.'})
  $script:privacyReport=$items
  if($script:featureList){
    $script:featureList.Items.Clear()
    foreach($item in $items){
      $line="{0}  |  {1}" -f $item.Feature,$item.Status
      $script:featureList.Items.Add($line) | Out-Null
    }
  }
  Log "Read-only privacy and optional-feature scan completed (Windows build $build). No settings changed."
  return $items
}


function ApplyPrivacyToggle([string]$feature,[bool]$enabled) {
  $settings=@{
    'Advertising ID'=@{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo';Name='Enabled';Value=0}
    'Tailored experiences'=@{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy';Name='TailoredExperiencesWithDiagnosticDataEnabled';Value=0}
    'Content suggestions'=@{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager';Name='SubscribedContent-338389Enabled';Value=0}
    'Windows tips'=@{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager';Name='SoftLandingEnabled';Value=0}
    'Suggested app installs'=@{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager';Name='SilentInstalledAppsEnabled';Value=0}
    'Settings suggestions'=@{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced';Name='SystemPaneSuggestionsEnabled';Value=0}
    'Widgets icon'=@{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced';Name='TaskbarDa';Value=0}
    'Copilot policy'=@{Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot';Name='TurnOffWindowsCopilot';Value=1}
  }
  if(-not $settings.ContainsKey($feature)){throw "Unknown privacy setting: $feature"}
  $item=$settings[$feature]
  $value=if($enabled){[int]$item.Value}else{[int](1-$item.Value)}
  $description=switch($feature){
    'Advertising ID' {if($enabled){'Disable per-user advertising ID'}else{'Allow per-user advertising ID preference'}}
    'Tailored experiences' {if($enabled){'Disable tailored experiences preference'}else{'Allow tailored experiences preference'}}
    'Content suggestions' {if($enabled){'Disable selected consumer content suggestions'}else{'Allow selected consumer content suggestions'}}
    'Windows tips' {if($enabled){'Disable the per-user Windows tips preference'}else{'Allow the per-user Windows tips preference'}}
    'Suggested app installs' {if($enabled){'Disable the per-user suggested app installation preference'}else{'Allow the per-user suggested app installation preference'}}
    'Settings suggestions' {if($enabled){'Disable per-user Settings suggestions'}else{'Allow per-user Settings suggestions'}}
    'Widgets icon' {if($enabled){'Hide Widgets taskbar icon'}else{'Show Widgets taskbar icon'}}
    'Copilot policy' {if($enabled){'Set per-user policy to turn off Windows Copilot where supported'}else{'Remove this per-user Copilot policy override'}}
  }
  $answer=[Windows.Forms.MessageBox]::Show($description + [Environment]::NewLine + [Environment]::NewLine + 'A backup will be saved before changing the registry. Continue?',$feature,[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question)
  if($answer -ne [Windows.Forms.DialogResult]::Yes){return $false}
  if($feature -eq 'Copilot policy' -and -not $enabled){
    # Restore policy absence only when no prior snapshot exists is not safe; use the regular reversible writer for the default value.
  }
  SetDwordReversible $item.Path $item.Name $value
  if($feature -eq 'Widgets icon'){
    Log 'Widgets toggle controls taskbar icon visibility only; it does not uninstall or stop the Widgets package.'
  }
  if($feature -eq 'Copilot policy'){
    Log 'Copilot policy may be ignored on some Windows editions/builds and does not uninstall the Copilot app.'
  }
  return $true
}
function SyncPrivacyToggles {
  if(-not $script:privacyToggles){return}
  $map=@{
    'Advertising ID'=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo','Enabled',0)
    'Tailored experiences'=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy','TailoredExperiencesWithDiagnosticDataEnabled',0)
    'Content suggestions'=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager','SubscribedContent-338389Enabled',0)
    'Windows tips'=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager','SoftLandingEnabled',0)
    'Suggested app installs'=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager','SilentInstalledAppsEnabled',0)
    'Settings suggestions'=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced','SystemPaneSuggestionsEnabled',0)
    'Widgets icon'=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced','TaskbarDa',0)
    'Copilot policy'=@('HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot','TurnOffWindowsCopilot',1)
  }
  foreach($feature in $map.Keys){
    $entry=$map[$feature]
    $raw=GetRegistrySettingStatus $entry[0] $entry[1]
    $control=$script:privacyToggles[$feature]
    $control.Checked=($raw -ne 'Not configured' -and [string]$raw -eq [string]$entry[2])
  }
}

function Optimize {
  $items=@(
    @{Title='Disable per-user advertising ID';Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo';Name='Enabled';Value=0},
    @{Title='Disable tailored experiences';Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy';Name='TailoredExperiencesWithDiagnosticDataEnabled';Value=0},
    @{Title='Reduce consumer content suggestions';Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager';Name='SubscribedContent-338389Enabled';Value=0},
    @{Title='Disable Windows tips preference';Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager';Name='SoftLandingEnabled';Value=0},
    @{Title='Disable suggested app installation preference';Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager';Name='SilentInstalledAppsEnabled';Value=0},
    @{Title='Disable Settings suggestions';Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced';Name='SystemPaneSuggestionsEnabled';Value=0}
  )
  $summary=($items | ForEach-Object {$_.Title}) -join [Environment]::NewLine
  $msg="The following reversible per-user settings will be changed:" + [Environment]::NewLine + $summary + [Environment]::NewLine + [Environment]::NewLine + 'This first release preserves Defender, Firewall, Windows Update, and essential services. Continue?'
  $answer=[Windows.Forms.MessageBox]::Show($msg,'Review full optimization',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question)
  if($answer -ne [Windows.Forms.DialogResult]::Yes){Log 'Optimization cancelled.';return}
  foreach($i in $items){SetDwordReversible $i.Path $i.Name $i.Value}
  SyncPrivacyToggles
  [void](ScanPrivacyFeatures)
  Log 'Initial safe optimization completed; sign-out or restart may be required.'
  RefreshBackupList
  [Windows.Forms.MessageBox]::Show('Selected settings applied. Backups and logs are in ' + $Root,'UHD 620 Overdrive') | Out-Null
}

function GetAIControlReport {
  $rows=New-Object System.Collections.Generic.List[object]
  $definitions=@(
    @{Feature='Windows Copilot (legacy policy)';Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot';Name='TurnOffWindowsCopilot';Scope='User';Detail='Legacy policy is deprecated and does not reliably control the newer Copilot app experience.'},
    @{Feature='Click to Do';Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsAI';Name='DisableClickToDo';Scope='User';Detail='Windows AI policy; availability depends on Windows 11 build and supported feature rollout.'},
    @{Feature='Recall snapshot saving';Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsAI';Name='DisableAIDataAnalysis';Scope='User';Detail='Disables saving snapshots for Recall. Applying this policy can delete snapshots already saved by Recall.'},
    @{Feature='Paint Cocreator';Path='HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\Paint';Name='DisableCocreator';Scope='Device';Detail='Device-level policy. This app reports it but does not change machine-wide policy.'},
    @{Feature='Paint Generative Fill';Path='HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\Paint';Name='DisableGenerativeFill';Scope='Device';Detail='Device-level policy. This app reports it but does not change machine-wide policy.'},
    @{Feature='Paint Image Creator';Path='HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\Paint';Name='DisableImageCreator';Scope='Device';Detail='Device-level policy. This app reports it but does not change machine-wide policy.'},
    @{Feature='Paint AI features';Path='HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\Paint';Name='DisableCocreator';Scope='Device';Detail='The separate Paint AI switches below are independently controlled; this entry is a compatibility summary only.'},
    @{Feature='Notepad AI';Path='HKLM:\Software\Policies\WindowsNotepad';Name='DisableAIFeatures';Scope='Device';Detail='Machine-wide Notepad policy; this app reports it but does not change machine-wide policy.'}
  )
  foreach($item in $definitions){
    $raw=GetRegistrySettingStatus $item.Path $item.Name
    $status=if($raw -eq 'Not configured'){'Not configured'}elseif($raw -eq 'Could not inspect'){'Could not inspect'}elseif([string]$raw -eq '1'){'Disabled by policy'}else{'Policy value: ' + [string]$raw}
    $rows.Add([pscustomobject]@{Feature=$item.Feature;Status=$status;Scope=$item.Scope;Detail=$item.Detail;Path=$item.Path;Name=$item.Name})
  }
  foreach($appName in @('*Copilot*','*Recall*')){
    try{
      $packages=@(Get-AppxPackage -Name $appName -ErrorAction Stop)
      if($packages.Count -gt 0){
        foreach($pkg in $packages){$rows.Add([pscustomobject]@{Feature='Installed package';Status='Detected: ' + $pkg.Name;Scope='Inventory';Detail='Package presence only. This does not prove the feature is active or running.';Path='';Name=''})}
      }else{$rows.Add([pscustomobject]@{Feature='Package search ' + $appName;Status='No current-user package detected';Scope='Inventory';Detail='This does not rule out machine-wide installation, web experiences, or other AI applications.';Path='';Name=''})}
    }catch{$rows.Add([pscustomobject]@{Feature='Package search ' + $appName;Status='Query unavailable';Scope='Inventory';Detail=$_.Exception.Message;Path='';Name=''})}
  }
  $script:aiControlReport=$rows
  if($script:aiReportList){
    $script:aiReportList.Items.Clear()
    foreach($row in $rows){[void]$script:aiReportList.Items.Add(('{0} | {1} | {2}' -f $row.Feature,$row.Status,$row.Scope))}
  }
  Log 'AI feature and policy inventory completed; no settings changed.'
  return $rows
}
function SyncAIToggles {
  if(-not $script:aiToggles){return}
  $map=@{
    'Windows Copilot (legacy policy)'=@('HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot','TurnOffWindowsCopilot')
    'Click to Do'=@('HKCU:\Software\Policies\Microsoft\Windows\WindowsAI','DisableClickToDo')
    'Recall snapshot saving'=@('HKCU:\Software\Policies\Microsoft\Windows\WindowsAI','DisableAIDataAnalysis')
    'Paint Cocreator'=@('HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\Paint','DisableCocreator')
    'Paint Generative Fill'=@('HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\Paint','DisableGenerativeFill')
    'Paint Image Creator'=@('HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\Paint','DisableImageCreator')
    'Notepad AI'=@('HKLM:\Software\Policies\WindowsNotepad','DisableAIFeatures')
  }
  foreach($feature in $map.Keys){
    $entry=$map[$feature]
    $raw=GetRegistrySettingStatus $entry[0] $entry[1]
    $script:aiToggles[$feature].Checked=($raw -ne 'Not configured' -and [string]$raw -eq '1')
    if($feature -in @('Paint Cocreator','Paint Generative Fill','Paint Image Creator','Notepad AI')){$script:aiToggles[$feature].Enabled=(Test-IsAdministrator)}
  }
}
function ApplyAIToggle([string]$feature,[bool]$enabled) {
  $settings=@{
    'Windows Copilot (legacy policy)'=@{Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot';Name='TurnOffWindowsCopilot';Value=1}
    'Click to Do'=@{Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsAI';Name='DisableClickToDo';Value=1}
    'Recall snapshot saving'=@{Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsAI';Name='DisableAIDataAnalysis';Value=1}
    'Paint Cocreator'=@{Path='HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\Paint';Name='DisableCocreator';Value=1}
    'Paint Generative Fill'=@{Path='HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\Paint';Name='DisableGenerativeFill';Value=1}
    'Paint Image Creator'=@{Path='HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\Paint';Name='DisableImageCreator';Value=1}
    'Notepad AI'=@{Path='HKLM:\Software\Policies\WindowsNotepad';Name='DisableAIFeatures';Value=1}
  }
  if(-not $settings.ContainsKey($feature)){throw "Unknown AI control: $feature"}
  $item=$settings[$feature]
  $value=if($enabled){[int]$item.Value}else{0}
  $description=switch($feature){
    'Windows Copilot (legacy policy)' {if($enabled){'Apply the legacy per-user Windows Copilot disable policy. Microsoft marks this policy deprecated; it may not control the newer Copilot app.'}else{'Set the legacy Windows Copilot policy to its default enabled/not-configured value.'}}
    'Click to Do' {if($enabled){'Disable Click to Do through the supported per-user Windows AI policy, where available.'}else{'Set the Click to Do policy to its default enabled/not-configured value.'}}
    'Recall snapshot saving' {if($enabled){'Disable saving snapshots for Recall. IMPORTANT: Microsoft documents that applying this policy can delete snapshots already saved by Recall.'}else{'Allow the user choice for Recall snapshot saving again. This does not enable Recall by itself.'}}
    'Paint Cocreator' {if($enabled){'Disable Paint Cocreator through a machine-wide Windows policy.'}else{'Set the Paint Cocreator policy to its default enabled value.'}}
    'Paint Generative Fill' {if($enabled){'Disable Paint Generative Fill through a machine-wide Windows policy.'}else{'Set the Paint Generative Fill policy to its default enabled value.'}}
    'Paint Image Creator' {if($enabled){'Disable Paint Image Creator through a machine-wide Windows policy.'}else{'Set the Paint Image Creator policy to its default enabled value.'}}
    'Notepad AI' {if($enabled){'Disable Notepad AI features through a machine-wide Windows policy.'}else{'Set the Notepad AI policy to its default enabled value.'}}
  }
  $answer=[Windows.Forms.MessageBox]::Show($description + [Environment]::NewLine + [Environment]::NewLine + 'A registry backup will be saved before changing this setting. Continue?',$feature,[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning)
  if($answer -ne [Windows.Forms.DialogResult]::Yes){return $false}
  SetDwordReversible $item.Path $item.Name $value
  SyncAIToggles
  [void](GetAIControlReport)
  return $true
}

function GetGameProfiles {
  if(-not (Test-Path -LiteralPath $script:GameProfilesFile)){return @()}
  try{
    $data=Get-Content -LiteralPath $script:GameProfilesFile -Raw|ConvertFrom-Json
    if($null -eq $data){return @()}
    return @($data|Where-Object {$_.ProcessName -match '^[A-Za-z0-9_.-]+$' -and $_.PriorityClass -in @('Normal','AboveNormal')})
  }catch{Log "Game profile file could not be read: $($_.Exception.Message)";return @()}
}
function SaveGameProfiles($profiles) {
  $profiles|ConvertTo-Json -Depth 4|Set-Content -LiteralPath $script:GameProfilesFile -Encoding UTF8
}
function RefreshGameProfiles {
  if(-not $script:gameProfileList){return}
  $script:gameProfileList.Items.Clear()
  $script:gameProfiles=@(GetGameProfiles)
  foreach($profile in $script:gameProfiles){
    $resolution=if($profile.Resolution){$profile.Resolution}else{'Native / game default'}
    $preset=if($profile.GraphicsPreset){$profile.GraphicsPreset}else{'Balanced'}
    [void]$script:gameProfileList.Items.Add("$($profile.ProcessName) — $($profile.PriorityClass) — $resolution / $preset")
  }
  $script:gameProfileStatus.Text="Saved profiles: $($script:gameProfiles.Count). Profiles apply only when you press Apply."
}
function SaveGameProfile {
  $name=[IO.Path]::GetFileNameWithoutExtension($script:game.Text.Trim())
  if($name -notmatch '^[A-Za-z0-9_.-]+$'){[Windows.Forms.MessageBox]::Show('Enter a valid game process name, without .exe.','Game profile')|Out-Null;return}
  $priority=[string]$script:gamePriority.SelectedItem
  if($priority -notin @('Normal','AboveNormal')){$priority='AboveNormal'}
  $resolution=[string]$script:gameResolution.SelectedItem
  if($resolution -notin @('1280x720','1366x768','1600x900','Native / game default')){$resolution='1280x720'}
  $preset=[string]$script:gameGraphicsPreset.SelectedItem
  if($preset -notin @('Low','Balanced')){$preset='Low'}
  $profiles=@(GetGameProfiles|Where-Object {$_.ProcessName -ine $name})
  $profiles+= [pscustomobject]@{ProcessName=$name;PriorityClass=$priority;Resolution=$resolution;GraphicsPreset=$preset}
  SaveGameProfiles $profiles
  RefreshGameProfiles
  Log "Saved game profile for $name ($priority; $resolution; $preset graphics guidance)."
}
function LoadFoxholeOptimizationProfile {
  $script:game.Text='Foxhole'
  $script:gamePriority.SelectedItem='Normal'
  $script:gameResolution.SelectedItem='1280x720'
  $script:gameGraphicsPreset.SelectedItem='Low'
  SaveGameProfile
  $script:gameProfileStatus.Text='Foxhole starter profile saved. Use Detect running apps while the game is open to confirm its executable name.'
  Log 'Loaded Foxhole starter profile: 1280x720, Low graphics guidance, Normal process priority.'
}
function SelectGameProfile {
  $index=$script:gameProfileList.SelectedIndex
  if($index -lt 0 -or $index -ge $script:gameProfiles.Count){return $false}
  $profile=$script:gameProfiles[$index]
  $script:game.Text=$profile.ProcessName
  $script:gamePriority.SelectedItem=$profile.PriorityClass
  $resolution=if($profile.Resolution){[string]$profile.Resolution}else{'1280x720'}
  if($script:gameResolution.Items.Contains($resolution)){$script:gameResolution.SelectedItem=$resolution}else{$script:gameResolution.SelectedItem='1280x720'}
  $preset=if($profile.GraphicsPreset){[string]$profile.GraphicsPreset}else{'Low'}
  if($script:gameGraphicsPreset.Items.Contains($preset)){$script:gameGraphicsPreset.SelectedItem=$preset}else{$script:gameGraphicsPreset.SelectedItem='Low'}
  return $true
}
function GetVisibleGameCandidates {
  $excluded=@('explorer','searchhost','startmenuexperiencehost','shellexperiencehost','textinputhost','applicationframehost','systemsettings','taskmgr','uhd620-overdrive')
  $ownPid=$PID
  return @(Get-Process -ErrorAction SilentlyContinue|Where-Object {
    $_.Id -ne $ownPid -and $_.MainWindowHandle -ne 0 -and
    -not [string]::IsNullOrWhiteSpace($_.MainWindowTitle) -and
    $_.ProcessName -notin $excluded
  }|Sort-Object ProcessName,Id)
}
function RefreshDetectedGames {
  if(-not $script:detectedGameList){return}
  $script:detectedGameList.Items.Clear()
  $script:detectedGameCandidates=@(GetVisibleGameCandidates)
  foreach($candidate in $script:detectedGameCandidates){
    [void]$script:detectedGameList.Items.Add("$($candidate.ProcessName) (PID $($candidate.Id)) — $($candidate.MainWindowTitle)")
  }
  if($script:detectedGameStatus){$script:detectedGameStatus.Text="Found $($script:detectedGameCandidates.Count) visible application window(s). Detection is heuristic; select the correct game."}
}
function UseDetectedGame {
  $index=$script:detectedGameList.SelectedIndex
  if($index -lt 0 -or $index -ge $script:detectedGameCandidates.Count){
    [Windows.Forms.MessageBox]::Show('Select a detected application first.','Game detection')|Out-Null
    return
  }
  $candidate=$script:detectedGameCandidates[$index]
  $script:game.Text=$candidate.ProcessName
  $profileIndex=-1
  for($i=0;$i -lt $script:gameProfiles.Count;$i++){
    if($script:gameProfiles[$i].ProcessName -ieq $candidate.ProcessName){$profileIndex=$i;break}
  }
  if($profileIndex -ge 0){
    $script:gameProfileList.SelectedIndex=$profileIndex
    [void](SelectGameProfile)
    Log "Detected $($candidate.ProcessName); loaded its saved game profile."
  }else{
    Log "Detected $($candidate.ProcessName). No saved profile exists yet; choose settings and save a profile."
  }
  RefreshGameProcessStatus
  return $true
}
function ShowDetectedGamesDialog {
  $dialog=New-Object Windows.Forms.Form
  $script:detectedDialog=$dialog
  $dialog.Text='Detect running games / applications'
  $dialog.Size=New-Object Drawing.Size(760,440)
  $dialog.StartPosition='CenterParent'
  $dialog.BackColor=[Drawing.Color]::FromArgb(29,35,45)
  $dialog.ForeColor=[Drawing.Color]::Gainsboro
  $script:detectedGameList=New-Object Windows.Forms.ListBox
  $script:detectedGameList.Location='15,15'
  $script:detectedGameList.Size='710,290'
  $script:detectedGameList.Anchor='Top,Bottom,Left,Right'
  $dialog.Controls.Add($script:detectedGameList)
  $script:detectedGameStatus=New-Object Windows.Forms.Label
  $script:detectedGameStatus.Text='Detection has not been run.'
  $script:detectedGameStatus.Location='15,315'
  $script:detectedGameStatus.Size='710,35'
  $dialog.Controls.Add($script:detectedGameStatus)
  $refresh=New-Object Windows.Forms.Button
  $refresh.Text='Refresh list';$refresh.Location='15,355';$refresh.Size='150,35'
  $dialog.Controls.Add($refresh)
  $use=New-Object Windows.Forms.Button
  $use.Text='Use selected app';$use.Location='180,355';$use.Size='170,35'
  $dialog.Controls.Add($use)
  $close=New-Object Windows.Forms.Button
  $close.Text='Close';$close.Location='575,355';$close.Size='150,35'
  $dialog.Controls.Add($close)
  $refresh.Add_Click({RefreshDetectedGames})
  $use.Add_Click({if(UseDetectedGame){$script:detectedDialog.Close()}})
  $dialog.Add_Shown({RefreshDetectedGames})
  $close.Add_Click({$script:detectedDialog.Close()})
  [void]$dialog.ShowDialog($f)
}
function GetFramePacingSummary([string]$csvPath,[string]$processName,[string]$captureLabel='') {
  if(-not(Test-Path -LiteralPath $csvPath)){throw 'PresentMon did not create a CSV file. Check its console output and permissions.'}
  $rows=@(Import-Csv -LiteralPath $csvPath -ErrorAction Stop)
  if($rows.Count -eq 0){throw 'The capture contains no frame records. Confirm the game was rendering during the capture.'}
  $column=$null
  foreach($candidate in @('MsBetweenPresents','MsBetweenDisplayChange')){
    if($rows[0].PSObject.Properties.Name -contains $candidate){$column=$candidate;break}
  }
  if(-not $column){throw ('No supported frame-time column was found. CSV columns: '+($rows[0].PSObject.Properties.Name -join ', '))}
  $times=New-Object 'System.Collections.Generic.List[double]'
  foreach($row in $rows){
    $value=0.0
    if([double]::TryParse([string]$row.$column,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$value) -and $value -gt 0 -and $value -lt 1000){$times.Add($value)}
  }
  if($times.Count -lt 30){throw "Only $($times.Count) valid frame-time samples were found. Capture a longer gameplay segment."}
  $sorted=@($times|Sort-Object)
  $avg=[math]::Round((($times|Measure-Object -Average).Average),2)
  $p95Index=[math]::Min($sorted.Count-1,[math]::Max(0,[math]::Ceiling($sorted.Count*0.95)-1))
  $p99Index=[math]::Min($sorted.Count-1,[math]::Max(0,[math]::Ceiling($sorted.Count*0.99)-1))
  $p999Index=[math]::Min($sorted.Count-1,[math]::Max(0,[math]::Ceiling($sorted.Count*0.999)-1))
  $p95=[math]::Round($sorted[$p95Index],2);$p99=[math]::Round($sorted[$p99Index],2);$p999=[math]::Round($sorted[$p999Index],2)
  $fps=[math]::Round(1000/$avg,1);$low1=[math]::Round(1000/$p99,1);$low01=[math]::Round(1000/$p999,1)
  $summary=[pscustomobject]@{TimestampUtc=[DateTime]::UtcNow.ToString('o');ProcessName=$processName;CaptureLabel=$captureLabel;Frames=$times.Count;AverageFrameTimeMs=$avg;AverageFpsFromFrameTime=$fps;P95FrameTimeMs=$p95;P99FrameTimeMs=$p99;P99_9FrameTimeMs=$p999;Approx1PercentLowFps=$low1;Approx0_1PercentLowFps=$low01;FrameTimeColumn=$column;CsvPath=$csvPath}
  $history=Join-Path $env:LOCALAPPDATA 'UHD620Overdrive\frame-pacing-history.jsonl'
  $summary|ConvertTo-Json -Compress|Add-Content -LiteralPath $history -Encoding UTF8
  return $summary
}
function ShowFramePacingAnalyzer {
  $name=[IO.Path]::GetFileNameWithoutExtension($script:game.Text.Trim())
  if($name -notmatch '^[A-Za-z0-9_.-]+$'){[Windows.Forms.MessageBox]::Show('Load a game profile or enter a valid process name first.','Frame pacing analyzer')|Out-Null;return}
  $dialog=New-Object Windows.Forms.Form
  $dialog.Text='Frame pacing analyzer — '+$name;$dialog.Size=New-Object Drawing.Size(760,470);$dialog.StartPosition='CenterParent'
  $intro=New-Object Windows.Forms.Label;$intro.Text='PresentMon captures per-frame timing for 60 seconds. Keep the game running and play normally.';$intro.Location='15,12';$intro.Size='710,42';$dialog.Controls.Add($intro)
  $pathBox=New-Object Windows.Forms.TextBox;$pathBox.Location='15,75';$pathBox.Size='560,25';$pathBox.Anchor='Top,Left,Right';$dialog.Controls.Add($pathBox)
  $browse=New-Object Windows.Forms.Button;$browse.Text='Browse PresentMon...';$browse.Location='590,72';$browse.Size='135,30';$browse.Anchor='Top,Right';$dialog.Controls.Add($browse)
  $labelCaption=New-Object Windows.Forms.Label;$labelCaption.Text='Capture label (optional — e.g. 720p Low — frontline):';$labelCaption.Location='15,108';$labelCaption.Size='350,22';$dialog.Controls.Add($labelCaption)
  $labelBox=New-Object Windows.Forms.TextBox;$labelBox.Location='365,105';$labelBox.Size='360,25';$labelBox.Anchor='Top,Left,Right';$dialog.Controls.Add($labelBox)
  $output=New-Object Windows.Forms.TextBox;$output.Multiline=$true;$output.ReadOnly=$true;$output.ScrollBars='Vertical';$output.Font=New-Object Drawing.Font('Consolas',9);$output.Location='15,140';$output.Size='710,225';$output.Anchor='Top,Bottom,Left,Right';$dialog.Controls.Add($output)
  $status=New-Object Windows.Forms.Label;$status.Text='Select PresentMon.exe, then start a capture.';$status.Location='15,375';$status.Size='710,25';$status.Anchor='Bottom,Left,Right';$dialog.Controls.Add($status)
  $capture=New-Object Windows.Forms.Button;$capture.Text='Capture 60 seconds';$capture.Location='15,410';$capture.Size='180,32';$capture.Anchor='Bottom,Left';$dialog.Controls.Add($capture)
  $close=New-Object Windows.Forms.Button;$close.Text='Close';$close.Location='605,410';$close.Size='120,32';$close.Anchor='Bottom,Right';$dialog.Controls.Add($close)
  $script:frameCaptureTimer=$null;$script:frameCaptureProcess=$null
  $browse.Add_Click({
    $picker=New-Object Windows.Forms.OpenFileDialog;$picker.Title='Select PresentMon console executable';$picker.Filter='PresentMon executable (PresentMon.exe)|PresentMon.exe|Executable files (*.exe)|*.exe'
    if($picker.ShowDialog($dialog) -eq [Windows.Forms.DialogResult]::OK){$pathBox.Text=$picker.FileName};$picker.Dispose()
  })
  $capture.Add_Click({
    $exe=$pathBox.Text.Trim()
    if(-not(Test-Path -LiteralPath $exe -PathType Leaf) -or [IO.Path]::GetFileName($exe) -ine 'PresentMon.exe'){[Windows.Forms.MessageBox]::Show('Select the official PresentMon.exe file.','Frame pacing analyzer')|Out-Null;return}
    if(@(Get-Process -Name $name -ErrorAction SilentlyContinue).Count -eq 0){[Windows.Forms.MessageBox]::Show('The selected game is not running. Start it first.','Frame pacing analyzer')|Out-Null;return}
    $folder=Join-Path $env:LOCALAPPDATA 'UHD620Overdrive\FramePacing';New-Item -ItemType Directory -Path $folder -Force|Out-Null
    $script:frameCaptureLabel=$labelBox.Text.Trim()
    $csv=Join-Path $folder ($name+'-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'.csv')
    $argsText='-process_name "'+$name+'.exe" -output_file "'+$csv+'" -timed 60 -terminate_after_timed -no_console_stats'
    try{
      $info=New-Object Diagnostics.ProcessStartInfo;$info.FileName=$exe;$info.Arguments=$argsText;$info.WorkingDirectory=(Split-Path -Parent $exe);$info.UseShellExecute=$true
      $script:frameCaptureProcess=[Diagnostics.Process]::Start($info);if(-not $script:frameCaptureProcess){throw 'PresentMon did not start.'}
      $capture.Enabled=$false;$status.Text='Capturing for 60 seconds. Return to the game and play normally.';$output.Text='Capture started: '+(Get-Date).ToString('s')
      $script:frameCaptureTimer=New-Object Windows.Forms.Timer;$script:frameCaptureTimer.Interval=1000
      $script:frameCaptureTimer.Add_Tick({
        try{
          if($script:frameCaptureProcess.HasExited){
            $script:frameCaptureTimer.Stop();$script:frameCaptureTimer.Dispose();$script:frameCaptureTimer=$null;$capture.Enabled=$true
            $summary=GetFramePacingSummary $csv $name $script:frameCaptureLabel
            $output.Text=('Label: {0}{9}Frames: {1}{9}Average frame time: {2} ms{9}Average FPS (derived): {3}{9}P95 frame time: {4} ms{9}P99 frame time: {5} ms{9}Approx. 1% low: {6} FPS{9}Approx. 0.1% low: {7} FPS{9}CSV: {8}{9}{9}Higher percentile frame times indicate longer frames and potential stutter.' -f $(if($summary.CaptureLabel){$summary.CaptureLabel}else{'(unlabelled)'}),$summary.Frames,$summary.AverageFrameTimeMs,$summary.AverageFpsFromFrameTime,$summary.P95FrameTimeMs,$summary.P99FrameTimeMs,$summary.Approx1PercentLowFps,$summary.Approx0_1PercentLowFps,$csv,[Environment]::NewLine)
            $status.Text='Capture complete. Summary saved to local history.';Log ('Frame pacing capture completed for '+$name+' ('+$summary.Frames+' frames).')
          }
        }catch{$script:frameCaptureTimer.Stop();$script:frameCaptureTimer.Dispose();$script:frameCaptureTimer=$null;$capture.Enabled=$true;$status.Text='Capture analysis failed.';$output.AppendText([Environment]::NewLine+$_.Exception.Message);Log ('Frame pacing analysis failed: '+$_.Exception.Message)}
      })
      $script:frameCaptureTimer.Start()
    }catch{$capture.Enabled=$true;$status.Text='Could not start PresentMon.';$output.AppendText([Environment]::NewLine+$_.Exception.Message);Log ('PresentMon launch failed: '+$_.Exception.Message)}
  })
  $close.Add_Click({if($script:frameCaptureTimer){$script:frameCaptureTimer.Stop();$script:frameCaptureTimer.Dispose();$script:frameCaptureTimer=$null};$dialog.Close()})
  [void]$dialog.ShowDialog($f)
}
function GetFramePacingHistory {
  $path=Join-Path $env:LOCALAPPDATA 'UHD620Overdrive\frame-pacing-history.jsonl'
  $records=New-Object 'System.Collections.Generic.List[object]'
  if(-not(Test-Path -LiteralPath $path)){return @()}
  foreach($line in @(Get-Content -LiteralPath $path -ErrorAction SilentlyContinue)){
    if([string]::IsNullOrWhiteSpace($line)){continue}
    try{
      $item=$line|ConvertFrom-Json -ErrorAction Stop
      if($item.ProcessName -and $item.CsvPath -and $item.Frames -gt 0 -and $item.AverageFpsFromFrameTime -gt 0){
        $records.Add($item)
      }
    }catch{continue}
  }
  return @($records|Sort-Object TimestampUtc -Descending)
}
function ShowFramePacingComparison {
  $records=@(GetFramePacingHistory)
  if($records.Count -eq 0){
    [Windows.Forms.MessageBox]::Show('No valid frame-pacing captures were found yet. Run the Frame pacing analyzer first.','Frame pacing comparisons')|Out-Null
    return
  }
  $dialog=New-Object Windows.Forms.Form
  $dialog.Text='Frame pacing history and comparison';$dialog.Size=New-Object Drawing.Size(900,610);$dialog.StartPosition='CenterParent'
  $intro=New-Object Windows.Forms.Label
  $intro.Text='Select exactly two captures to compare. Use the same game scene, duration, power plan and in-game settings for meaningful results.'
  $intro.Location='15,12';$intro.Size='850,38';$dialog.Controls.Add($intro)
  $list=New-Object Windows.Forms.ListBox
  $list.SelectionMode='MultiExtended';$list.HorizontalScrollbar=$true
  $list.Location='15,58';$list.Size='850,210';$list.Anchor='Top,Left,Right';$dialog.Controls.Add($list)
  $script:framePacingHistoryItems=$records
  foreach($record in $records){
    $stamp=$record.TimestampUtc
    try{$stamp=([DateTime]::Parse($record.TimestampUtc).ToLocalTime()).ToString('yyyy-MM-dd HH:mm:ss')}catch{}
    $captureName=if($record.CaptureLabel){$record.CaptureLabel}else{'(unlabelled)'}
    $label='{0} | {1} | {2} | {3} FPS | P99 {4} ms | 1% low {5} | {6} frames' -f $stamp,$record.ProcessName,$captureName,$record.AverageFpsFromFrameTime,$record.P99FrameTimeMs,$record.Approx1PercentLowFps,$record.Frames
    [void]$list.Items.Add($label)
  }
  $detail=New-Object Windows.Forms.TextBox
  $detail.Multiline=$true;$detail.ReadOnly=$true;$detail.ScrollBars='Vertical';$detail.Font=New-Object Drawing.Font('Consolas',9)
  $detail.Location='15,280';$detail.Size='850,230';$detail.Anchor='Top,Bottom,Left,Right';$dialog.Controls.Add($detail)
  $compare=New-Object Windows.Forms.Button;$compare.Text='Compare selected (2)';$compare.Location='15,525';$compare.Size='175,32';$compare.Anchor='Bottom,Left';$dialog.Controls.Add($compare)
  $openCsv=New-Object Windows.Forms.Button;$openCsv.Text='Open selected CSV';$openCsv.Location='205,525';$openCsv.Size='155,32';$openCsv.Anchor='Bottom,Left';$dialog.Controls.Add($openCsv)
  $refresh=New-Object Windows.Forms.Button;$refresh.Text='Refresh history';$refresh.Location='375,525';$refresh.Size='145,32';$refresh.Anchor='Bottom,Left';$dialog.Controls.Add($refresh)
  $close=New-Object Windows.Forms.Button;$close.Text='Close';$close.Location='745,525';$close.Size='120,32';$close.Anchor='Bottom,Right';$dialog.Controls.Add($close)
  $list.Add_SelectedIndexChanged({
    if($list.SelectedIndices.Count -eq 1){
      $r=$script:framePacingHistoryItems[$list.SelectedIndices[0]]
      $detail.Text=($r|ConvertTo-Json -Depth 5)
    }
  })
  $compare.Add_Click({
    if($list.SelectedIndices.Count -ne 2){
      [Windows.Forms.MessageBox]::Show('Select exactly two capture records.','Frame pacing comparisons')|Out-Null
      return
    }
    $a=$script:framePacingHistoryItems[$list.SelectedIndices[0]]
    $b=$script:framePacingHistoryItems[$list.SelectedIndices[1]]
    $fpsDelta=[math]::Round([double]$a.AverageFpsFromFrameTime-[double]$b.AverageFpsFromFrameTime,1)
    $p99Delta=[math]::Round([double]$a.P99FrameTimeMs-[double]$b.P99FrameTimeMs,2)
    $lowDelta=[math]::Round([double]$a.Approx1PercentLowFps-[double]$b.Approx1PercentLowFps,1)
    $detail.Text=@(
      'CAPTURE A (newer/first selected)'
      ('Game: {0} | Label: {1} | Frames: {2} | Average FPS: {3} | P99: {4} ms | Approx. 1% low: {5} FPS' -f $a.ProcessName,$(if($a.CaptureLabel){$a.CaptureLabel}else{'(unlabelled)'}),$a.Frames,$a.AverageFpsFromFrameTime,$a.P99FrameTimeMs,$a.Approx1PercentLowFps)
      ('Timestamp: '+$a.TimestampUtc)
      ('CSV: '+$a.CsvPath)
      ''
      'CAPTURE B (second selected)'
      ('Game: {0} | Label: {1} | Frames: {2} | Average FPS: {3} | P99: {4} ms | Approx. 1% low: {5} FPS' -f $b.ProcessName,$(if($b.CaptureLabel){$b.CaptureLabel}else{'(unlabelled)'}),$b.Frames,$b.AverageFpsFromFrameTime,$b.P99FrameTimeMs,$b.Approx1PercentLowFps)
      ('Timestamp: '+$b.TimestampUtc)
      ('CSV: '+$b.CsvPath)
      ''
      'A minus B'
      ('Average FPS: {0} FPS' -f $fpsDelta)
      ('P99 frame time: {0} ms (negative means shorter frames in A)' -f $p99Delta)
      ('Approx. 1% low: {0} FPS' -f $lowDelta)
      ''
      'Interpretation: this is a descriptive comparison, not proof that a resolution or graphics setting caused the difference. Keep scene, duration, game state, power plan, background load and PresentMon version as consistent as possible.'
    ) -join [Environment]::NewLine
  })
  $openCsv.Add_Click({
    if($list.SelectedIndices.Count -ne 1){[Windows.Forms.MessageBox]::Show('Select one capture first.','Open capture CSV')|Out-Null;return}
    $r=$script:framePacingHistoryItems[$list.SelectedIndices[0]]
    if(Test-Path -LiteralPath $r.CsvPath -PathType Leaf){Start-Process -FilePath $r.CsvPath}
    else{[Windows.Forms.MessageBox]::Show('The original CSV is no longer at the saved path.','Open capture CSV')|Out-Null}
  })
  $refresh.Add_Click({
    $updated=@(GetFramePacingHistory)
    $script:framePacingHistoryItems=$updated;$list.Items.Clear()
    foreach($record in $updated){
      $stamp=$record.TimestampUtc
      try{$stamp=([DateTime]::Parse($record.TimestampUtc).ToLocalTime()).ToString('yyyy-MM-dd HH:mm:ss')}catch{}
      $captureName=if($record.CaptureLabel){$record.CaptureLabel}else{'(unlabelled)'}
      [void]$list.Items.Add(('{0} | {1} | {2} | {3} FPS | P99 {4} ms | 1% low {5} | {6} frames' -f $stamp,$record.ProcessName,$captureName,$record.AverageFpsFromFrameTime,$record.P99FrameTimeMs,$record.Approx1PercentLowFps,$record.Frames))
    }
    $detail.Clear()
  })
  $close.Add_Click({$dialog.Close()})
  [void]$dialog.ShowDialog($f)
}
function ShowGamePerformanceMonitor {
  $name=[IO.Path]::GetFileNameWithoutExtension($script:game.Text.Trim())
  if($name -notmatch '^[A-Za-z0-9_.-]+$'){[Windows.Forms.MessageBox]::Show('Enter a game process name first.','Performance monitor')|Out-Null;return}
  $dialog=New-Object Windows.Forms.Form;$script:performanceDialog=$dialog
  $dialog.Text=('Game performance monitor — '+$name);$dialog.Size=New-Object Drawing.Size(700,390);$dialog.StartPosition='CenterParent'
  $dialog.BackColor=[Drawing.Color]::FromArgb(29,35,45);$dialog.ForeColor=[Drawing.Color]::Gainsboro
  $status=New-Object Windows.Forms.Label;$status.Text='Samples every 2.5 seconds. Start monitoring when the game is running.';$status.Location='15,15';$status.Size='650,40';$dialog.Controls.Add($status)
  $output=New-Object Windows.Forms.TextBox;$output.Multiline=$true;$output.ReadOnly=$true;$output.ScrollBars='Vertical';$output.Font=New-Object Drawing.Font('Consolas',9);$output.Location='15,60';$output.Size='650,225';$output.Anchor='Top,Bottom,Left,Right';$dialog.Controls.Add($output)
  $start=New-Object Windows.Forms.Button;$start.Text='Start monitoring';$start.Location='15,300';$start.Size='145,35';$dialog.Controls.Add($start)
  $stop=New-Object Windows.Forms.Button;$stop.Text='Stop and save';$stop.Location='175,300';$stop.Size='145,35';$stop.Enabled=$false;$dialog.Controls.Add($stop)
  $close=New-Object Windows.Forms.Button;$close.Text='Close';$close.Location='530,300';$close.Size='135,35';$dialog.Controls.Add($close)
  $script:performanceName=$name;$script:performanceOutput=$output;$script:performanceStatus=$status;$script:performanceStart=$start;$script:performanceStop=$stop;$script:performanceState=$null
  $script:performanceTimer=New-Object Windows.Forms.Timer;$script:performanceTimer.Interval=2500
  $script:performanceTimer.Add_Tick({
    $st=$script:performanceState;if(-not $st){return};$now=[DateTime]::UtcNow;$elapsed=($now-$st.LastUtc).TotalSeconds;if($elapsed -le 0){return}
    $cpu=0.0;$ram=0L;$count=0
    foreach($p in @(Get-Process -Name $st.Name -ErrorAction SilentlyContinue)){try{$k=[string]$p.Id;$v=$p.TotalProcessorTime.TotalSeconds;if($st.Prev.ContainsKey($k)){$d=$v-[double]$st.Prev[$k];if($d -ge 0){$cpu+=$d}};$st.Prev[$k]=$v;$ram+=[long]$p.WorkingSet64;$count++}catch{}}
    $cores=[Math]::Max(1,[int]$env:NUMBER_OF_PROCESSORS);$pct=[Math]::Round(($cpu/$elapsed/$cores)*100,1);$mb=[Math]::Round($ram/1MB,1)
    $sample=[pscustomobject]@{TimestampUtc=$now.ToString('o');ProcessName=$st.Name;ProcessCount=$count;CpuPercent=$pct;WorkingSetMB=$mb};$st.Samples.Add($sample)
    try{$sample|ConvertTo-Json -Compress|Add-Content -LiteralPath $st.Path -Encoding UTF8}catch{Log ('Game monitor save failed: '+$_.Exception.Message)}
    $st.LastUtc=$now;$script:performanceOutput.AppendText(('{0} CPU {1}% RAM {2} MB processes {3}' -f $now.ToLocalTime().ToString('HH:mm:ss'),$pct,$mb,$count)+[Environment]::NewLine)
    $script:performanceStatus.Text=('Monitoring '+$st.Name+' — '+$st.Samples.Count+' samples; CPU normalized across '+$cores+' logical processors.')
    if($count -eq 0){$script:performanceTimer.Stop();$script:performanceStart.Enabled=$false;$script:performanceStop.Enabled=$true;$script:performanceStatus.Text='Game process exited. Press Stop and save to view the session summary.'}
  })
  $start.Add_Click({
    $initial=@(Get-Process -Name $script:performanceName -ErrorAction SilentlyContinue)
    if($initial.Count -eq 0){[Windows.Forms.MessageBox]::Show('The selected game is not running. Start it first, then try again.','Performance monitor')|Out-Null;return}
    $path=Join-Path $env:LOCALAPPDATA 'UHD620Overdrive\game-performance.jsonl';$dir=Split-Path -Parent $path;if(-not(Test-Path -LiteralPath $dir)){New-Item -ItemType Directory -Path $dir -Force|Out-Null}
    $previous=@{};foreach($p in $initial){try{$previous[[string]$p.Id]=$p.TotalProcessorTime.TotalSeconds}catch{}}
    $script:performanceState=[pscustomobject]@{Name=$script:performanceName;Path=$path;Prev=$previous;LastUtc=[DateTime]::UtcNow;Samples=(New-Object 'System.Collections.Generic.List[object]')}
    $script:performanceTimer.Start();$script:performanceStart.Enabled=$false;$script:performanceStop.Enabled=$true;$script:performanceStatus.Text=('Recording to '+$path);$script:performanceOutput.AppendText(('Started '+(Get-Date).ToString('s'))+[Environment]::NewLine);Log ('Started game monitor for '+$script:performanceName)
  })
  $stop.Add_Click({
    $script:performanceTimer.Stop();$st=$script:performanceState
    if($st -and $st.Samples.Count -gt 0){$cp=@($st.Samples|ForEach-Object{$_.CpuPercent});$mm=@($st.Samples|ForEach-Object{$_.WorkingSetMB});$summary=('Session: {0} samples; CPU avg/peak {1}%/{2}%; RAM avg/peak {3}/{4} MB.' -f $st.Samples.Count,[Math]::Round(($cp|Measure-Object -Average).Average,1),[Math]::Round(($cp|Measure-Object -Maximum).Maximum,1),[Math]::Round(($mm|Measure-Object -Average).Average,1),[Math]::Round(($mm|Measure-Object -Maximum).Maximum,1));$script:performanceOutput.AppendText($summary+[Environment]::NewLine);Log $summary}else{$script:performanceOutput.AppendText('No samples captured.'+[Environment]::NewLine)}
    $script:performanceStart.Enabled=$true;$script:performanceStop.Enabled=$false;$script:performanceStatus.Text='Monitoring stopped. Captured samples remain in the local JSONL log.'
  })
  $close.Add_Click({$script:performanceTimer.Stop();$script:performanceState=$null;$script:performanceDialog.Close()})
  $dialog.Add_FormClosing({if($script:performanceTimer){$script:performanceTimer.Stop();$script:performanceTimer.Dispose()};$script:performanceState=$null})
  [void]$dialog.ShowDialog($f)
}
function GetGamePerformanceSessions {
  $path=Join-Path $env:LOCALAPPDATA 'UHD620Overdrive\game-performance.jsonl'
  $sessions=New-Object 'System.Collections.Generic.List[object]'
  if(-not(Test-Path -LiteralPath $path)){return @()}
  $current=$null
  foreach($line in (Get-Content -LiteralPath $path -ErrorAction SilentlyContinue)){
    if([string]::IsNullOrWhiteSpace($line)){continue}
    try{$sample=$line|ConvertFrom-Json -ErrorAction Stop}catch{continue}
    if(-not $sample.TimestampUtc -or -not $sample.ProcessName){continue}
    try{$stamp=[DateTime]::Parse([string]$sample.TimestampUtc,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::RoundtripKind)}catch{continue}
    $newSession=$false
    if(-not $current){$newSession=$true}
    elseif([string]$sample.ProcessName -ne $current.ProcessName){$newSession=$true}
    elseif(($stamp-$current.LastSample).TotalSeconds -gt 15){$newSession=$true}
    if($newSession){
      $current=[pscustomobject]@{ProcessName=[string]$sample.ProcessName;Start=$stamp;End=$stamp;LastSample=$stamp;Samples=(New-Object 'System.Collections.Generic.List[object]')}
      $sessions.Add($current)
    }
    $cpuValue=0.0;$ramValue=0.0
    try{$cpuValue=[double]$sample.CpuPercent}catch{}
    try{$ramValue=[double]$sample.WorkingSetMB}catch{}
    $current.Samples.Add([pscustomobject]@{CpuPercent=$cpuValue;WorkingSetMB=$ramValue;Timestamp=$stamp})
    $current.End=$stamp;$current.LastSample=$stamp
  }
  return @($sessions.ToArray())
}
function ShowGamePerformanceHistory {
  $dialog=New-Object Windows.Forms.Form
  $dialog.Text='Game performance history'
  $dialog.Size=New-Object Drawing.Size(850,570)
  $dialog.StartPosition='CenterParent'
  $dialog.BackColor=[Drawing.Color]::FromArgb(29,35,45)
  $dialog.ForeColor=[Drawing.Color]::Gainsboro
  $hint=New-Object Windows.Forms.Label
  $hint.Text='Sessions are inferred from sample timestamps and process names. Select one session for details or two to compare.'
  $hint.Location='15,12';$hint.Size='800,35';$dialog.Controls.Add($hint)
  $list=New-Object Windows.Forms.ListBox
  $list.Location='15,55';$list.Size='805,220';$list.SelectionMode='MultiExtended'
  $list.Anchor='Top,Left,Right';$dialog.Controls.Add($list)
  $details=New-Object Windows.Forms.TextBox
  $details.Location='15,290';$details.Size='805,190';$details.Multiline=$true
  $details.ReadOnly=$true;$details.ScrollBars='Vertical'
  $details.Font=New-Object Drawing.Font('Consolas',9)
  $details.Anchor='Top,Bottom,Left,Right';$dialog.Controls.Add($details)
  $refresh=New-Object Windows.Forms.Button
  $refresh.Text='Refresh history';$refresh.Location='15,490';$refresh.Size='145,35';$dialog.Controls.Add($refresh)
  $compare=New-Object Windows.Forms.Button
  $compare.Text='Compare selected';$compare.Location='175,490';$compare.Size='155,35';$dialog.Controls.Add($compare)
  $close=New-Object Windows.Forms.Button
  $close.Text='Close';$close.Location='685,490';$close.Size='135,35';$dialog.Controls.Add($close)
  $script:historyList=$list;$script:historyDetails=$details;$script:historySessions=@()
  $refresh.Add_Click({
    $script:historySessions=@(GetGamePerformanceSessions)
    $script:historyList.Items.Clear()
    foreach($session in $script:historySessions){
      $cpu=@($session.Samples|ForEach-Object{[double]$_.CpuPercent})
      $ram=@($session.Samples|ForEach-Object{[double]$_.WorkingSetMB})
      $avgCpu=[Math]::Round(($cpu|Measure-Object -Average).Average,1)
      $peakCpu=[Math]::Round(($cpu|Measure-Object -Maximum).Maximum,1)
      $avgRam=[Math]::Round(($ram|Measure-Object -Average).Average,1)
      $peakRam=[Math]::Round(($ram|Measure-Object -Maximum).Maximum,1)
      $session|Add-Member -NotePropertyName AverageCpu -NotePropertyValue $avgCpu -Force
      $session|Add-Member -NotePropertyName PeakCpu -NotePropertyValue $peakCpu -Force
      $session|Add-Member -NotePropertyName AverageRam -NotePropertyValue $avgRam -Force
      $session|Add-Member -NotePropertyName PeakRam -NotePropertyValue $peakRam -Force
      $label=('{0} | {1} | {2} samples | CPU avg/peak {3}/{4}% | RAM avg/peak {5}/{6} MB' -f $session.ProcessName,$session.Start.ToLocalTime().ToString('yyyy-MM-dd HH:mm'),$session.Samples.Count,$avgCpu,$peakCpu,$avgRam,$peakRam)
      [void]$script:historyList.Items.Add($label)
    }
    if($script:historySessions.Count -eq 0){$script:historyDetails.Text='No recorded game sessions found. Start the Performance Monitor while a game is running.'}
    else{$script:historyDetails.Text=('Loaded {0} inferred sessions from the local performance log.' -f $script:historySessions.Count)}
  })
  $list.Add_SelectedIndexChanged({
    $indices=@($script:historyList.SelectedIndices)
    if($indices.Count -eq 1){
      $session=$script:historySessions[[int]$indices[0]]
      $nl=[Environment]::NewLine
      $script:historyDetails.Text=('Game: {0}{8}Start: {1}{8}End: {2}{8}Samples: {3}{8}Average CPU: {4}%{8}Peak CPU: {5}%{8}Average working set: {6} MB{8}Peak working set: {7} MB{8}{8}CPU is process CPU time normalized to total logical CPU capacity. RAM is aggregate working set.' -f $session.ProcessName,$session.Start.ToLocalTime(),$session.End.ToLocalTime(),$session.Samples.Count,$session.AverageCpu,$session.PeakCpu,$session.AverageRam,$session.PeakRam,$nl)
    }
  })
  $compare.Add_Click({
    $indices=@($script:historyList.SelectedIndices)
    if($indices.Count -ne 2){[Windows.Forms.MessageBox]::Show('Select exactly two sessions to compare.','Performance history')|Out-Null;return}
    $one=$script:historySessions[[int]$indices[0]];$two=$script:historySessions[[int]$indices[1]]
    $cpuDelta=[Math]::Round(($two.AverageCpu-$one.AverageCpu),1)
    $ramDelta=[Math]::Round(($two.AverageRam-$one.AverageRam),1)
    $cpuWord=if($cpuDelta -lt 0){'lower'}elseif($cpuDelta -gt 0){'higher'}else{'unchanged'}
    $ramWord=if($ramDelta -lt 0){'lower'}elseif($ramDelta -gt 0){'higher'}else{'unchanged'}
    $nl=[Environment]::NewLine
    $script:historyDetails.Text=('Session A: {0} — {1}{8}Session B: {2} — {3}{8}{8}Average CPU: {4}% vs {5}% ({6} {7} percentage points){8}Average working set: {9} MB vs {10} MB ({11} {12} MB){8}{8}This compares recorded process CPU and RAM only. It does not establish FPS, GPU load, temperatures, or causation.' -f $one.ProcessName,$one.Start.ToLocalTime(),$two.ProcessName,$two.Start.ToLocalTime(),$one.AverageCpu,$two.AverageCpu,$cpuDelta,$cpuWord,$nl,$one.AverageRam,$two.AverageRam,[Math]::Abs($ramDelta),$ramWord)
  })
  $close.Add_Click({$dialog.Close()})
  $refresh.PerformClick()
  [void]$dialog.ShowDialog($f)
}
function GetLiveSystemSnapshot {
  $stamp=(Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
  $cpuLoad=$null
  try{
    $processors=@(Get-CimInstance Win32_Processor -ErrorAction Stop)
    if($processors.Count -gt 0){
      $loads=@($processors|Where-Object {$null -ne $_.LoadPercentage}|ForEach-Object {[double]$_.LoadPercentage})
      if($loads.Count -gt 0){$cpuLoad=[math]::Round(($loads|Measure-Object -Average).Average,1)}
    }
  }catch{Log "Live CPU sample unavailable: $($_.Exception.Message)"}
  $memory=$null
  try{
    $os=Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    $total=[math]::Round($os.TotalVisibleMemorySize/1MB,2)
    $available=[math]::Round($os.FreePhysicalMemory/1MB,2)
    $memory=[pscustomobject]@{TotalGB=$total;AvailableGB=$available;UsedGB=[math]::Round($total-$available,2);UsedPercent=if($total -gt 0){[math]::Round(100*($total-$available)/$total,1)}else{$null}}
  }catch{Log "Live memory sample unavailable: $($_.Exception.Message)"}
  $battery=@()
  try{$battery=@(Get-CimInstance Win32_Battery -ErrorAction Stop|ForEach-Object {[pscustomobject]@{Name=$_.Name;ChargePercent=$_.EstimatedChargeRemaining;Status=[string]$_.Status;EstimatedRuntimeMinutes=$_.EstimatedRunTime}})}catch{Log "Live battery sample unavailable: $($_.Exception.Message)"}
  $volumes=@()
  try{$volumes=@(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction Stop|ForEach-Object {[pscustomobject]@{Drive=$_.DeviceID;FreeGB=if($_.FreeSpace){[math]::Round($_.FreeSpace/1GB,1)}else{0};SizeGB=if($_.Size){[math]::Round($_.Size/1GB,1)}else{$null}}})}catch{Log "Live disk sample unavailable: $($_.Exception.Message)"}
  $power='Unavailable'
  try{$power=(powercfg /getactivescheme 2>$null)-join ' '}catch{}
  [pscustomobject]@{SampledAt=$stamp;CpuLoadPercent=$cpuLoad;Memory=$memory;Battery=$battery;FixedVolumes=$volumes;ActivePowerPlan=$power;GpuUtilization='Not queried: no reliable GPU utilization provider is configured.';Temperature='Not available from this Windows inventory.'}
}
function UpdateLiveSystemMonitor {
  if(-not $script:liveMonitorOutput){return}
  try{
    $snapshot=GetLiveSystemSnapshot
    $script:liveMonitorOutput.Text=$snapshot|ConvertTo-Json -Depth 5
  }catch{$script:liveMonitorOutput.Text="Live monitor sample failed: $($_.Exception.Message)"}
}
function ShowGameOptimizationAdvisor {
  $dialog=New-Object Windows.Forms.Form
  $dialog.Text='Game optimization advisor'
  $dialog.Size=New-Object Drawing.Size(780,540)
  $dialog.StartPosition='CenterParent'
  $dialog.BackColor=[Drawing.Color]::FromArgb(29,35,45)
  $dialog.ForeColor=[Drawing.Color]::Gainsboro
  $intro=New-Object Windows.Forms.Label
  $intro.Text='Evidence-based suggestions from your recorded sessions and Intel UHD 620 profile. Nothing is changed automatically.'
  $intro.Location='15,12';$intro.Size='735,40';$dialog.Controls.Add($intro)
  $report=New-Object Windows.Forms.TextBox
  $report.Location='15,60';$report.Size='735,385';$report.Multiline=$true
  $report.ReadOnly=$true;$report.ScrollBars='Vertical'
  $report.Font=New-Object Drawing.Font('Consolas',9)
  $report.Anchor='Top,Bottom,Left,Right';$dialog.Controls.Add($report)
  $close=New-Object Windows.Forms.Button
  $close.Text='Close';$close.Location='615,455';$close.Size='135,35';$dialog.Controls.Add($close)
  $sessions=@(GetGamePerformanceSessions)
  if($sessions.Count -eq 0){
    $nl=[Environment]::NewLine
    $report.Text=('No performance sessions are recorded yet.'+$nl+$nl+'Start a game, open Gaming > Performance Monitor, and record a session first.'+$nl+$nl+'UHD 620 starting point:'+$nl+'- Try 1280x720 and Low preset for demanding games.'+$nl+'- Lower shadows, ambient occlusion, reflections, and antialiasing first.'+$nl+'- Try a 30 FPS cap if frame pacing is uneven.'+$nl+'- Keep textures at Low or Medium depending on stability.')
  }else{
    $latest=$sessions[$sessions.Count-1]
    $cpu=@($latest.Samples|ForEach-Object{[double]$_.CpuPercent})
    $ram=@($latest.Samples|ForEach-Object{[double]$_.WorkingSetMB})
    $avgCpu=[Math]::Round(($cpu|Measure-Object -Average).Average,1)
    $peakCpu=[Math]::Round(($cpu|Measure-Object -Maximum).Maximum,1)
    $avgRam=[Math]::Round(($ram|Measure-Object -Average).Average,1)
    $peakRam=[Math]::Round(($ram|Measure-Object -Maximum).Maximum,1)
    $previous=$null
    for($n=$sessions.Count-2;$n -ge 0;$n--){if($sessions[$n].ProcessName -eq $latest.ProcessName){$previous=$sessions[$n];break}}
    $lines=New-Object 'System.Collections.Generic.List[string]'
    $lines.Add(('GAME: {0}' -f $latest.ProcessName))
    $lines.Add(('LATEST SESSION: {0} | {1} samples' -f $latest.Start.ToLocalTime().ToString('yyyy-MM-dd HH:mm'),$latest.Samples.Count))
    $lines.Add(('CPU average / peak: {0}% / {1}%' -f $avgCpu,$peakCpu))
    $lines.Add(('Working-set RAM average / peak: {0} / {1} MB' -f $avgRam,$peakRam))
    $lines.Add('')
    $lines.Add('RECOMMENDED STARTING SETTINGS FOR INTEL UHD 620')
    $lines.Add('- Resolution: start at 1280x720 for demanding 3D games.')
    $lines.Add('- Preset: Low; raise individual settings only after a stable test.')
    $lines.Add('- Lower shadows, ambient occlusion, reflections, and antialiasing first.')
    $lines.Add('- Try a 30 FPS cap when frame pacing is uneven; use 60 only if stable.')
    $lines.Add('- Textures: Low or Medium depending on visual glitches and memory pressure.')
    $lines.Add('')
    $lines.Add('SESSION-BASED OBSERVATIONS')
    if($latest.Samples.Count -lt 5){$lines.Add('- This session has fewer than five samples; collect a longer run before comparing.')}
    if($previous){
      $oldCpu=@($previous.Samples|ForEach-Object{[double]$_.CpuPercent})
      $oldRam=@($previous.Samples|ForEach-Object{[double]$_.WorkingSetMB})
      $oldAvgCpu=[Math]::Round(($oldCpu|Measure-Object -Average).Average,1)
      $oldAvgRam=[Math]::Round(($oldRam|Measure-Object -Average).Average,1)
      $cpuDiff=[Math]::Round($avgCpu-$oldAvgCpu,1)
      $ramDiff=[Math]::Round($avgRam-$oldAvgRam,1)
      $lines.Add(('Compared with previous recorded {0} session:' -f $latest.ProcessName))
      $lines.Add(('  Average process CPU: {0}% vs {1}% ({2:+0.0;-0.0;0.0} percentage points)' -f $avgCpu,$oldAvgCpu,$cpuDiff))
      $lines.Add(('  Average working set: {0} MB vs {1} MB ({2:+0.0;-0.0;0.0} MB)' -f $avgRam,$oldAvgRam,$ramDiff))
      if($cpuDiff -ge 5){$lines.Add('- Process CPU rose noticeably. If gameplay felt worse too, test an in-game FPS cap and reduce CPU-heavy view distance, crowd, or simulation settings where available.')}
      elseif($cpuDiff -le -5){$lines.Add('- Process CPU was lower. Keep the same scene and frame cap in future tests to make comparisons more meaningful.')}
      else{$lines.Add('- Process CPU was broadly similar to the previous session.')}
      if($ramDiff -ge 150){$lines.Add('- Process working-set RAM increased. If the game stutters or system memory is tight, try one-step-lower textures and close unused browser tabs.')}
      elseif($ramDiff -le -150){$lines.Add('- Process working-set RAM was lower than the previous session.')}
      else{$lines.Add('- Process working-set RAM was broadly similar to the previous session.')}
    }else{$lines.Add('- No earlier session for this game was found. Record another session under similar gameplay conditions to compare.')}
    $lines.Add('')
    $lines.Add('IMPORTANT LIMITS')
    $lines.Add('- Process CPU percentage is normalized across logical processors; it is not total system CPU usage.')
    $lines.Add('- Working set is memory currently resident for this process group, not total system memory pressure.')
    $lines.Add('- GPU utilization, temperatures, FPS, frame times, and the exact game scene are not measured.')
    $lines.Add('- These observations do not prove a bottleneck or that a setting caused a change.')
    $report.Text=$lines -join [Environment]::NewLine
  }
  $close.Add_Click({$dialog.Close()})
  [void]$dialog.ShowDialog($f)
}
function ShowGameGraphicsGuide {
  $name=[IO.Path]::GetFileNameWithoutExtension($script:game.Text.Trim())
  if($name -notmatch '^[A-Za-z0-9_.-]+$'){
    [Windows.Forms.MessageBox]::Show('Enter a valid game process name or load a saved profile first.','Graphics guide')|Out-Null
    return
  }
  $resolution=[string]$script:gameResolution.SelectedItem
  $preset=[string]$script:gameGraphicsPreset.SelectedItem
  if($resolution -notin @('1280x720','1366x768','1600x900','Native / game default')){$resolution='1280x720'}
  if($preset -notin @('Low','Balanced')){$preset='Low'}
  if($name -match '(?i)^foxhole$'){
    $lines=@(
      'GAME: FOXHOLE — INTEL UHD 620 STARTER PROFILE'
      'Hardware target: Core i5-8365U, Intel UHD Graphics 620, 16 GB RAM'
      'Starting resolution: 1280x720'
      'Graphics preset: Low'
      'Process priority: Normal (no priority boost applied by default)'
      ''
      'IN-GAME TUNING'
      '- Start with the lowest available overall graphics preset.'
      '- Reduce or disable shadows and other expensive visual effects first.'
      '- Keep anti-aliasing and post-processing at Off or Low where those options exist.'
      '- Start with a 30 FPS in-game cap if the game offers one; remove the cap only to test whether frame pacing remains stable.'
      '- Keep textures Low initially; test Medium only if system memory remains available and stutter does not increase.'
      '- Use 1280x720 first. Try a higher resolution only after the busy-scene test is stable.'
      ''
      'REPEATABLE TEST PLAN'
      '1. Plug the laptop into AC power and use the same Windows power plan for every comparison.'
      '2. Record a 3–5 minute quiet-area session.'
      '3. Record a similar-length ordinary frontline session.'
      '4. Record a similar-length busy battle session.'
      '5. Compare frame-pacing captures plus perceived smoothness; keep scenes and conditions as consistent as possible.'
      ''
      'IMPORTANT LIMITS'
      '- UHD 620 is below Foxhole published minimum GPU requirements; no target FPS can be promised.'
      '- Frame pacing captures do not measure GPU utilization or temperatures.'
      '- Process CPU/RAM history alone cannot prove a graphics bottleneck or a specific FPS improvement.'
      '- Detection may show a different executable name on your Steam installation. Use Detect running apps while Foxhole is open and select the actual game process if needed.'
      '- This profile does not edit Foxhole configuration files or force graphics settings.'
    )
    [Windows.Forms.MessageBox]::Show(($lines -join [Environment]::NewLine),'Foxhole UHD 620 starter profile',[Windows.Forms.MessageBoxButtons]::OK,[Windows.Forms.MessageBoxIcon]::Information)|Out-Null
    Log 'Displayed Foxhole-specific UHD 620 tuning and repeatable test guidance.'
    return
  }
  $lines=@(
    "Game: $name"
    "Suggested resolution: $resolution"
    "Suggested preset: $preset"
    ''
    'Use in-game graphics options as the starting point:'
    'Shadows: Low or Off'
    'Ambient occlusion and reflections: Off or Low'
    'Anti-aliasing: Off or the lowest option'
    'Textures: Medium if memory use remains stable; otherwise Low'
    'Frame rate: use a stable in-game cap if frame pacing is uneven'
    ''
    'This guide does not edit game files or change graphics settings automatically. Windows has no universal safe interface for changing every game internal graphics options.'
  )
  [Windows.Forms.MessageBox]::Show(($lines -join [Environment]::NewLine),'Per-game graphics guide',[Windows.Forms.MessageBoxButtons]::OK,[Windows.Forms.MessageBoxIcon]::Information)|Out-Null
  Log "Displayed manual graphics guidance for $name ($resolution; $preset)."
}
function DeleteGameProfile {
  $index=$script:gameProfileList.SelectedIndex
  if($index -lt 0 -or $index -ge $script:gameProfiles.Count){return}
  $profile=$script:gameProfiles[$index]
  $answer=[Windows.Forms.MessageBox]::Show("Delete the saved profile for $($profile.ProcessName)? This does not affect a running game.",'Delete game profile',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question)
  if($answer -ne [Windows.Forms.DialogResult]::Yes){return}
  $profiles=@(GetGameProfiles|Where-Object {$_.ProcessName -ine $profile.ProcessName})
  SaveGameProfiles $profiles
  RefreshGameProfiles
  Log "Deleted game profile for $($profile.ProcessName)."
}
function GetRunningGameProcesses {
  $name=[IO.Path]::GetFileNameWithoutExtension($script:game.Text.Trim())
  if($name -notmatch '^[A-Za-z0-9_.-]+$'){return @()}
  return @(Get-Process -Name $name -ErrorAction SilentlyContinue)
}
function RefreshGameProcessStatus {
  if(-not $script:gameProcessStatus){return}
  foreach($key in @($script:gamePriorityRecovery.Keys)){
    $stillRunning=Get-Process -Id ([int]$key) -ErrorAction SilentlyContinue
    if(-not $stillRunning){
      $record=$script:gamePriorityRecovery[[int]$key]
      Log "Game process $($record.ProcessName) PID $key exited; Windows discarded its temporary priority setting."
      $script:gamePriorityRecovery.Remove([int]$key)
    }
  }
  $processes=@(GetRunningGameProcesses)
  if($processes.Count -eq 0){$script:gameProcessStatus.Text='No matching game process currently detected.'}
  else{$script:gameProcessStatus.Text=($processes|ForEach-Object {"$($_.ProcessName) (PID $($_.Id)) — $($_.PriorityClass)"}) -join [Environment]::NewLine}
}
function GamePriority {
  $name=[IO.Path]::GetFileNameWithoutExtension($script:game.Text.Trim())
  if($name -notmatch '^[A-Za-z0-9_.-]+$'){[Windows.Forms.MessageBox]::Show('Enter a valid game process name, without .exe.','Gaming')|Out-Null;return}
  $processes=@(GetRunningGameProcesses)
  if($processes.Count -eq 0){[Windows.Forms.MessageBox]::Show("No running process named $name was found. Start the game first.",'Gaming')|Out-Null;RefreshGameProcessStatus;return}
  $priority=[string]$script:gamePriority.SelectedItem
  if($priority -notin @('Normal','AboveNormal')){$priority='AboveNormal'}
  foreach($process in $processes){
    try{
      $current=Get-Process -Id $process.Id -ErrorAction Stop
      if(-not $script:gamePriorityRecovery.ContainsKey([int]$current.Id)){
        $script:gamePriorityRecovery[[int]$current.Id]=[pscustomobject]@{ProcessName=$current.ProcessName;OriginalPriority=[string]$current.PriorityClass;AppliedPriority=$priority}
      }
      $current.PriorityClass=$priority
      Log "Game profile applied: $($current.ProcessName) PID $($current.Id), $($script:gamePriorityRecovery[[int]$current.Id].OriginalPriority) to $priority."
    }catch{Log "Game priority change failed: $($_.Exception.Message)"}
  }
  RefreshGameProcessStatus
}
function RestoreGamePriorities {
  foreach($key in @($script:gamePriorityRecovery.Keys)){
    $record=$script:gamePriorityRecovery[$key]
    try{
      $process=Get-Process -Id ([int]$key) -ErrorAction Stop
      $original=[System.Enum]::Parse([System.Diagnostics.ProcessPriorityClass],[string]$record.OriginalPriority)
      $process.PriorityClass=$original
      Log "Restored game priority: $($record.ProcessName) PID $key to $($record.OriginalPriority)."
    }catch{Log "Game process PID $key exited or priority restore failed: $($_.Exception.Message)"}
    $script:gamePriorityRecovery.Remove([int]$key)
  }
  RefreshGameProcessStatus
}
$f=New-Object Windows.Forms.Form
$f.Text='UHD 620 Overdrive';$f.Size=New-Object Drawing.Size(940,690);$f.MinimumSize=New-Object Drawing.Size(820,580);$f.StartPosition='CenterScreen'
$f.BackColor=[Drawing.Color]::FromArgb(20,24,32);$f.ForeColor=[Drawing.Color]::Gainsboro

function GetLiveSystemSnapshot {
  $cpuPercent=$null
  $cpuSource='Unavailable'
  try{
    $cpuSample=Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -ErrorAction Stop
    if($null -ne $cpuSample.PercentProcessorTime){$cpuPercent=[Math]::Max(0,[Math]::Min(100,[double]$cpuSample.PercentProcessorTime));$cpuSource='Windows performance provider'}
  }catch{}
  if($null -eq $cpuPercent){
    try{$cpu=Get-CimInstance Win32_Processor -ErrorAction Stop|Select-Object -First 1;if($null -ne $cpu.LoadPercentage){$cpuPercent=[Math]::Max(0,[Math]::Min(100,[double]$cpu.LoadPercentage));$cpuSource='Win32_Processor snapshot (fallback)'}}catch{}
  }
  $memoryPercent=$null;$usedGB=$null;$availableGB=$null;$totalGB=$null
  try{
    $os=Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    $totalKB=[double]$os.TotalVisibleMemorySize;$freeKB=[double]$os.FreePhysicalMemory
    if($totalKB -gt 0){$totalGB=[Math]::Round($totalKB/1MB,2);$availableGB=[Math]::Round($freeKB/1MB,2);$usedGB=[Math]::Round(($totalKB-$freeKB)/1MB,2);$memoryPercent=[Math]::Max(0,[Math]::Min(100,[Math]::Round(100*($totalKB-$freeKB)/$totalKB,1)))}
  }catch{}
  $battery=$null
  try{
    $b=Get-CimInstance Win32_Battery -ErrorAction Stop|Select-Object -First 1
    if($b){$battery=[pscustomobject]@{Name=$b.Name;ChargePercent=$b.EstimatedChargeRemaining;Status=[string]$b.Status;BatteryStatus=$b.BatteryStatus;EstimatedMinutes=$b.EstimatedRunTime}}
  }catch{}
  $power='Unavailable'
  try{$power=((& powercfg.exe /getactivescheme 2>$null) -join ' ').Trim();if(-not $power){$power='Unavailable'}}catch{}
  [pscustomobject]@{Collected=(Get-Date);CpuPercent=$cpuPercent;CpuSource=$cpuSource;MemoryPercent=$memoryPercent;MemoryUsedGB=$usedGB;MemoryAvailableGB=$availableGB;MemoryTotalGB=$totalGB;Battery=$battery;PowerPlan=$power;GpuTelemetry='Not available through this dashboard; no GPU utilization or temperature is inferred.'}
}
function UpdateLiveMonitor {
  if(-not $script:liveCpuValue){return}
  try{
    $snapshot=GetLiveSystemSnapshot
    if($null -ne $snapshot.CpuPercent){
      $script:liveCpuValue.Text=('{0:N0}%' -f $snapshot.CpuPercent)
      $script:liveCpuBar.Value=[int][Math]::Round($snapshot.CpuPercent)
      $script:liveCpuHistory.Add([double]$snapshot.CpuPercent)
      if($script:liveCpuHistory.Count -gt 24){$script:liveCpuHistory.RemoveAt(0)}
    }else{$script:liveCpuValue.Text='Unavailable';$script:liveCpuBar.Value=0}
    if($null -ne $snapshot.MemoryPercent){
      $script:liveMemoryValue.Text=('{0:N1}%  |  {1:N2} / {2:N2} GB used' -f $snapshot.MemoryPercent,$snapshot.MemoryUsedGB,$snapshot.MemoryTotalGB)
      $script:liveMemoryBar.Value=[int][Math]::Round($snapshot.MemoryPercent)
      $script:liveMemoryHistory.Add([double]$snapshot.MemoryPercent)
      if($script:liveMemoryHistory.Count -gt 24){$script:liveMemoryHistory.RemoveAt(0)}
    }else{$script:liveMemoryValue.Text='Unavailable';$script:liveMemoryBar.Value=0}
    if($snapshot.Battery -and $null -ne $snapshot.Battery.ChargePercent){
      $charge=[Math]::Max(0,[Math]::Min(100,[int]$snapshot.Battery.ChargePercent))
      $script:liveBatteryValue.Text=('{0}%  |  {1}  |  {2}' -f $charge,$snapshot.Battery.Status,$snapshot.Battery.Name)
      $script:liveBatteryBar.Value=$charge
      if($snapshot.Battery.EstimatedMinutes -and [int]$snapshot.Battery.EstimatedMinutes -gt 0){$script:liveBatteryValue.Text+='  |  est. '+[int]$snapshot.Battery.EstimatedMinutes+' min'}
    }else{$script:liveBatteryValue.Text='No battery data returned (desktop/provider dependent).';$script:liveBatteryBar.Value=0}
    $script:livePowerValue.Text=$snapshot.PowerPlan
    $script:liveCpuSource.Text=('CPU source: '+$snapshot.CpuSource)
    $script:liveGpuNote.Text=$snapshot.GpuTelemetry
    $script:liveUpdated.Text=('Last updated: '+$snapshot.Collected.ToString('HH:mm:ss'))
    $bars=[char[]]@('▁','▂','▃','▄','▅','▆','▇','█')
    $cpuSpark=if($script:liveCpuHistory.Count){-join @($script:liveCpuHistory|ForEach-Object{$bars[[Math]::Min(7,[Math]::Max(0,[int][Math]::Floor($_/12.51)))]})}else{'Waiting for samples'}
    $memSpark=if($script:liveMemoryHistory.Count){-join @($script:liveMemoryHistory|ForEach-Object{$bars[[Math]::Min(7,[Math]::Max(0,[int][Math]::Floor($_/12.51)))]})}else{'Waiting for samples'}
    $script:liveTrend.Text=("CPU  {0}{1}Memory  {2}{3}" -f $cpuSpark,[Environment]::NewLine,$memSpark,[Environment]::NewLine)
    $script:liveSampleCount.Text=('Rolling trend: latest {0} samples at approximately 2-second intervals.' -f $script:liveCpuHistory.Count)
  }catch{
    $script:liveUpdated.Text=('Refresh failed: '+$_.Exception.Message)
    Log ('Live monitor refresh failed: '+$_.Exception.Message)
  }
}
function SetLiveMonitorRunning([bool]$running) {
  if($running){$script:liveTimer.Start();$script:livePause.Text='Pause updates';UpdateLiveMonitor}
  else{$script:liveTimer.Stop();$script:livePause.Text='Resume updates'}
}

function GetPowerPlanEntries {
  $items=New-Object System.Collections.Generic.List[object]
  $output=& powercfg.exe /list 2>&1
  if($LASTEXITCODE -ne 0){throw "powercfg /list failed: $($output -join ' ')"}
  foreach($line in $output){
    if([string]$line -match '([A-Fa-f0-9]{8}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{12})\s+\((.*?)\)(\s+\*)?'){
      $items.Add([pscustomobject]@{Name=$matches[2].Trim();Guid=$matches[1];Active=([string]$line -match '\*')})
    }
  }
  return $items
}
function RefreshPowerPlans {
  $script:powerPlanList.Items.Clear()
  $script:powerPlans=@(GetPowerPlanEntries)
  foreach($plan in $script:powerPlans){
    $suffix=if($plan.Active){' [ACTIVE]'}else{''}
    [void]$script:powerPlanList.Items.Add("$($plan.Name)$suffix  —  $($plan.Guid)")
  }
  $script:powerPlanStatus.Text="Detected $($script:powerPlans.Count) available power plan(s)."
}
function SetSelectedPowerPlan {
  $index=$script:powerPlanList.SelectedIndex
  if($index -lt 0 -or $index -ge $script:powerPlans.Count){
    [Windows.Forms.MessageBox]::Show('Select a power plan first.','Power plan')|Out-Null;return
  }
  $plan=$script:powerPlans[$index]
  if($plan.Active){[Windows.Forms.MessageBox]::Show('That power plan is already active.','Power plan')|Out-Null;return}
  $message="Activate '$($plan.Name)'? This changes only the active Windows power plan. High-performance plans can increase heat, fan noise, and battery use."
  if([Windows.Forms.MessageBox]::Show($message,'Confirm power plan change',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning) -ne [Windows.Forms.DialogResult]::Yes){return}
  try{
    $recovery=Join-Path $Root 'PowerPlanRecovery.json'
    if(-not (Test-Path -LiteralPath $recovery)){
      $active=@($script:powerPlans|Where-Object Active|Select-Object -First 1)
      if($active.Count -eq 0){throw 'Could not identify the current active power plan; no change was made.'}
      [pscustomobject]@{PreviousGuid=$active[0].Guid;PreviousName=$active[0].Name;RecordedAt=(Get-Date).ToString('o')}|ConvertTo-Json -Depth 3|Set-Content -LiteralPath $recovery -Encoding UTF8
    }
    & powercfg.exe /setactive $plan.Guid
    if($LASTEXITCODE -ne 0){throw "Windows rejected the power plan change (exit code $LASTEXITCODE)."}
    $verified=@(GetPowerPlanEntries|Where-Object { $_.Active -and $_.Guid -eq $plan.Guid })
    if($verified.Count -ne 1){throw 'Windows did not confirm the selected plan as active. The recovery record was kept.'}
    Log "Activated and verified power plan $($plan.Name) ($($plan.Guid)); original plan saved for restore."
    RefreshPowerPlans
  }catch{
    Log "Power plan change failed: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Power plan change failed')|Out-Null
  }
}
function RestorePowerPlan {
  $recovery=Join-Path $Root 'PowerPlanRecovery.json'
  if(-not (Test-Path -LiteralPath $recovery)){
    [Windows.Forms.MessageBox]::Show('No saved previous power plan was found.','Restore power plan')|Out-Null;return
  }
  try{
    $data=Get-Content -LiteralPath $recovery -Raw|ConvertFrom-Json
    $savedGuid=[string]$data.PreviousGuid
    try{$parsedGuid=[guid]::Parse($savedGuid)}catch{throw 'The saved power-plan identifier is invalid; recovery was blocked.'}
    $available=@(GetPowerPlanEntries)
    $match=@($available|Where-Object { $_.Guid -eq $parsedGuid.ToString() })
    if($match.Count -eq 0){throw 'The previously active power plan is no longer installed. It was not recreated or modified.'}
    if([Windows.Forms.MessageBox]::Show("Restore '$($data.PreviousName)' as the active plan?",'Restore power plan',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question) -ne [Windows.Forms.DialogResult]::Yes){return}
    $guidText=$parsedGuid.ToString()
    & powercfg.exe /setactive $guidText
    if($LASTEXITCODE -ne 0){throw "Windows rejected the restore operation (exit code $LASTEXITCODE)."}
    $verified=@(GetPowerPlanEntries|Where-Object { $_.Active -and $_.Guid -eq $guidText })
    if($verified.Count -ne 1){throw 'Windows did not confirm the original plan as active. The recovery file was kept.'}
    Remove-Item -LiteralPath $recovery -Force
    Log "Restored and verified previous power plan $($data.PreviousName) ($($parsedGuid.ToString()))."
    RefreshPowerPlans
  }catch{
    Log "Power plan restore failed: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Power plan restore failed')|Out-Null
  }
}

$h=New-Object Windows.Forms.Label;$h.Text='UHD 620 OVERDRIVE  |  PERFORMANCE • PRIVACY • CONTROL';$h.Font=New-Object Drawing.Font('Segoe UI',15);$h.ForeColor=[Drawing.Color]::DeepSkyBlue;$h.Location='20,15';$h.Size='850,35';$f.Controls.Add($h)
$t=New-Object Windows.Forms.TabControl;$t.Location='20,60';$t.Size='880,510';$t.Anchor='Top,Bottom,Left,Right';$f.Controls.Add($t)
function Tab($name){$p=New-Object Windows.Forms.TabPage;$p.Text=$name;$p.BackColor=[Drawing.Color]::FromArgb(29,35,45);$p.ForeColor=[Drawing.Color]::Gainsboro;$t.TabPages.Add($p)|Out-Null;return $p}
function Btn($p,$label,$x,$y,$w=180){$b=New-Object Windows.Forms.Button;$b.Text=$label;$b.Location=New-Object Drawing.Point($x,$y);$b.Size=New-Object Drawing.Size($w,38);$b.BackColor=[Drawing.Color]::FromArgb(45,91,130);$b.ForeColor='White';$p.Controls.Add($b);return $b}
$home=Tab 'Dashboard'
$intro=New-Object Windows.Forms.Label;$intro.Text='Scan first. Review changes before applying the full optimization.';$intro.Location='20,18';$intro.Size='800,30';$home.Controls.Add($intro)
$scan=Btn $home 'Scan hardware' 20 65
$full=Btn $home 'FULL OPTIMIZATION' 215 65 220
$export=Btn $home 'Export report' 450 65
$script:diag=New-Object Windows.Forms.TextBox;$script:diag.Multiline=$true;$script:diag.ReadOnly=$true;$script:diag.ScrollBars='Vertical';$script:diag.Font=New-Object Drawing.Font('Consolas',9);$script:diag.Location='20,120';$script:diag.Size='820,320';$script:diag.Anchor='Top,Bottom,Left,Right';$home.Controls.Add($script:diag)
$live=Tab 'Live Monitor'
$liveIntro=New-Object Windows.Forms.Label;$liveIntro.Text='Read-only system snapshot, refreshed about every 2 seconds. Trends show recent samples from this app session.';$liveIntro.Location='20,12';$liveIntro.Size='820,38';$live.Controls.Add($liveIntro)
$liveCpuLabel=New-Object Windows.Forms.Label;$liveCpuLabel.Text='Total CPU load:';$liveCpuLabel.Location='20,65';$liveCpuLabel.Size='150,24';$live.Controls.Add($liveCpuLabel)
$script:liveCpuValue=New-Object Windows.Forms.Label;$script:liveCpuValue.Text='Waiting...';$script:liveCpuValue.Location='190,65';$script:liveCpuValue.Size='250,24';$live.Controls.Add($script:liveCpuValue)
$script:liveCpuBar=New-Object Windows.Forms.ProgressBar;$script:liveCpuBar.Location='20,92';$script:liveCpuBar.Size='790,22';$script:liveCpuBar.Maximum=100;$live.Controls.Add($script:liveCpuBar)
$script:liveCpuSource=New-Object Windows.Forms.Label;$script:liveCpuSource.Text='CPU source: waiting';$script:liveCpuSource.Location='20,118';$script:liveCpuSource.Size='790,22';$live.Controls.Add($script:liveCpuSource)
$liveMemLabel=New-Object Windows.Forms.Label;$liveMemLabel.Text='System memory:';$liveMemLabel.Location='20,155';$liveMemLabel.Size='150,24';$live.Controls.Add($liveMemLabel)
$script:liveMemoryValue=New-Object Windows.Forms.Label;$script:liveMemoryValue.Text='Waiting...';$script:liveMemoryValue.Location='190,155';$script:liveMemoryValue.Size='600,24';$live.Controls.Add($script:liveMemoryValue)
$script:liveMemoryBar=New-Object Windows.Forms.ProgressBar;$script:liveMemoryBar.Location='20,182';$script:liveMemoryBar.Size='790,22';$script:liveMemoryBar.Maximum=100;$live.Controls.Add($script:liveMemoryBar)
$liveBatteryLabel=New-Object Windows.Forms.Label;$liveBatteryLabel.Text='Battery:';$liveBatteryLabel.Location='20,220';$liveBatteryLabel.Size='150,24';$live.Controls.Add($liveBatteryLabel)
$script:liveBatteryValue=New-Object Windows.Forms.Label;$script:liveBatteryValue.Text='Waiting...';$script:liveBatteryValue.Location='190,220';$script:liveBatteryValue.Size='600,24';$live.Controls.Add($script:liveBatteryValue)
$script:liveBatteryBar=New-Object Windows.Forms.ProgressBar;$script:liveBatteryBar.Location='20,247';$script:liveBatteryBar.Size='790,22';$script:liveBatteryBar.Maximum=100;$live.Controls.Add($script:liveBatteryBar)
$livePowerLabel=New-Object Windows.Forms.Label;$livePowerLabel.Text='Active power plan:';$livePowerLabel.Location='20,285';$livePowerLabel.Size='150,24';$live.Controls.Add($livePowerLabel)
$script:livePowerValue=New-Object Windows.Forms.Label;$script:livePowerValue.Text='Waiting...';$script:livePowerValue.Location='190,285';$script:livePowerValue.Size='620,45';$live.Controls.Add($script:livePowerValue)
$liveTrendLabel=New-Object Windows.Forms.Label;$liveTrendLabel.Text='Recent trend:';$liveTrendLabel.Location='20,335';$liveTrendLabel.Size='150,24';$live.Controls.Add($liveTrendLabel)
$script:liveTrend=New-Object Windows.Forms.TextBox;$script:liveTrend.Multiline=$true;$script:liveTrend.ReadOnly=$true;$script:liveTrend.Font=New-Object Drawing.Font('Consolas',11);$script:liveTrend.Location='190,330';$script:liveTrend.Size='620,60';$live.Controls.Add($script:liveTrend)
$script:liveSampleCount=New-Object Windows.Forms.Label;$script:liveSampleCount.Text='Rolling trend: waiting for samples.';$script:liveSampleCount.Location='20,400';$script:liveSampleCount.Size='790,22';$live.Controls.Add($script:liveSampleCount)
$script:liveGpuNote=New-Object Windows.Forms.Label;$script:liveGpuNote.Text='GPU telemetry unavailable.';$script:liveGpuNote.Location='20,425';$script:liveGpuNote.Size='790,35';$live.Controls.Add($script:liveGpuNote)
$liveRefresh=Btn $live 'Refresh now' 20 465 160;$liveRefresh.Add_Click({UpdateLiveMonitor})
$script:livePause=Btn $live 'Pause updates' 195 465 170;$live.Controls.Add($script:livePause);$script:livePause.Add_Click({SetLiveMonitorRunning (-not $script:liveTimer.Enabled)})
$script:liveUpdated=New-Object Windows.Forms.Label;$script:liveUpdated.Text='Last updated: not yet';$script:liveUpdated.Location='390,473';$script:liveUpdated.Size='420,24';$live.Controls.Add($script:liveUpdated)
$script:liveCpuHistory=New-Object 'System.Collections.Generic.List[double]'
$script:liveMemoryHistory=New-Object 'System.Collections.Generic.List[double]'
$script:liveTimer=New-Object Windows.Forms.Timer;$script:liveTimer.Interval=2000;$script:liveTimer.Add_Tick({UpdateLiveMonitor})
$script:liveTimer.Start()
UpdateLiveMonitor

$privacy=Tab 'Privacy & AI'
$pt=New-Object Windows.Forms.Label;$pt.Text='Toggle optional per-user privacy and interface preferences. Windows build and hardware are informational; Recall is not supported on this UHD 620-class PC.';$pt.Location='20,12';$pt.Size='800,42';$privacy.Controls.Add($pt)
$sb=Btn $privacy 'Refresh status' 20 58 180;$sb.Add_Click({[void](ScanPrivacyFeatures);SyncPrivacyToggles;RefreshBackupList})
$script:privacyToggles=@{}
$toggleDefs=@(
  @{Key='Advertising ID';Text='Disable advertising ID';X=20;Y=108;W=240},
  @{Key='Tailored experiences';Text='Disable tailored experiences';X=280;Y=108;W=260},
  @{Key='Content suggestions';Text='Disable consumer suggestions';X=550;Y=108;W=260},
  @{Key='Widgets icon';Text='Hide Widgets taskbar icon';X=20;Y=145;W=240},
  @{Key='Copilot policy';Text='Block Copilot (policy, if supported)';X=280;Y=145;W=360},
  @{Key='Windows tips';Text='Disable Windows tips';X=20;Y=182;W=240},
  @{Key='Suggested app installs';Text='Block suggested app installs';X=280;Y=182;W=260},
  @{Key='Settings suggestions';Text='Disable Settings suggestions';X=550;Y=182;W=260}
)
foreach($def in $toggleDefs){
  $cb=New-Object Windows.Forms.CheckBox;$cb.Text=$def.Text;$cb.Location=New-Object Drawing.Point($def.X,$def.Y);$cb.Size=New-Object Drawing.Size($def.W,28);$cb.ForeColor=[Drawing.Color]::Gainsboro;$cb.BackColor=[Drawing.Color]::FromArgb(29,35,45);$privacy.Controls.Add($cb)
  $script:privacyToggles[$def.Key]=$cb
  $key=$def.Key
  $cb.Add_CheckedChanged({
    param($sender,$eventArgs)
    if($script:loadingPrivacyToggles){return}
    try{
      if(ApplyPrivacyToggle $key $sender.Checked){RefreshBackupList}
      else{$script:loadingPrivacyToggles=$true;SyncPrivacyToggles;$script:loadingPrivacyToggles=$false}
    }catch{
      Log "Privacy toggle failed ($key): $($_.Exception.Message)"
      [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Toggle failed')|Out-Null
      $script:loadingPrivacyToggles=$true;SyncPrivacyToggles;$script:loadingPrivacyToggles=$false
    }
  }.GetNewClosure())
}
$script:loadingPrivacyToggles=$true
SyncPrivacyToggles
$script:loadingPrivacyToggles=$false
$note=New-Object Windows.Forms.Label;$note.Text='Widgets control: hides/shows its taskbar icon only. Copilot policy is edition/build dependent and does not uninstall the app. Recall/NPU and Windows build are information-only.';$note.Location='20,218';$note.Size='800,42';$privacy.Controls.Add($note)
$script:featureList=New-Object Windows.Forms.ListBox;$script:featureList.Location='20,265';$script:featureList.Size='800,80';$script:featureList.Anchor='Top,Left,Right';$privacy.Controls.Add($script:featureList)
$script:backupList=New-Object Windows.Forms.ListBox;$script:backupList.Location='20,355';$script:backupList.Size='800,80';$script:backupList.Anchor='Top,Bottom,Left,Right';$privacy.Controls.Add($script:backupList)
$rb=Btn $privacy 'Restore selected backup' 20 455 220;$rb.Add_Click({RestoreSelectedBackup})
$rf=Btn $privacy 'Refresh backups' 255 455 180;$rf.Add_Click({RefreshBackupList})
$aiTab=Tab 'AI Controls'
$aiIntro=New-Object Windows.Forms.Label
$aiIntro.Text='Manage documented Windows AI policies individually. Device-only controls are reported, not changed. Third-party AI apps require their own uninstall or settings workflow.'
$aiIntro.Location='20,12';$aiIntro.Size='820,42';$aiTab.Controls.Add($aiIntro)
$aiScan=Btn $aiTab 'Scan AI features' 20 62 180;$aiScan.Add_Click({[void](GetAIControlReport);SyncAIToggles})
$aiApps=Btn $aiTab 'Open installed apps' 215 62 190;$aiApps.Add_Click({Start-Process 'ms-settings:appsfeatures'})
$script:aiToggles=@{}
$script:loadingAIToggles=$true
$aiDefs=@(
  @{Key='Windows Copilot (legacy policy)';Text='Disable legacy Windows Copilot policy';X=20;Y=108;W=280},
  @{Key='Click to Do';Text='Disable Click to Do';X=320;Y=108;W=220},
  @{Key='Recall snapshot saving';Text='Disable Recall snapshot saving';X=550;Y=108;W=270},
  @{Key='Paint Cocreator';Text='Disable Paint Cocreator (admin)';X=20;Y=145;W=280},
  @{Key='Paint Generative Fill';Text='Disable Paint Generative Fill (admin)';X=320;Y=145;W=280},
  @{Key='Paint Image Creator';Text='Disable Paint Image Creator (admin)';X=620;Y=145;W=260},
  @{Key='Notepad AI';Text='Disable Notepad AI (admin)';X=20;Y=180;W=280}
)
foreach($def in $aiDefs){
  $cb=New-Object Windows.Forms.CheckBox
  $cb.Text=$def.Text;$cb.Location=New-Object Drawing.Point($def.X,$def.Y);$cb.Size=New-Object Drawing.Size($def.W,30)
  $cb.ForeColor=[Drawing.Color]::Gainsboro;$cb.BackColor=[Drawing.Color]::FromArgb(29,35,45);$aiTab.Controls.Add($cb)
  $script:aiToggles[$def.Key]=$cb
  $key=$def.Key
  $cb.Add_CheckedChanged({
    param($sender,$eventArgs)
    if($script:loadingAIToggles){return}
    try{
      if(-not (ApplyAIToggle $key $sender.Checked)){
        $script:loadingAIToggles=$true;SyncAIToggles;$script:loadingAIToggles=$false
      }
    }catch{
      Log "AI toggle failed ($key): $($_.Exception.Message)"
      [Windows.Forms.MessageBox]::Show($_.Exception.Message,'AI control failed')|Out-Null
      $script:loadingAIToggles=$true;SyncAIToggles;$script:loadingAIToggles=$false
    }
  }.GetNewClosure())
}
$script:loadingAIToggles=$true
SyncAIToggles
$script:loadingAIToggles=$false
$aiCaution=New-Object Windows.Forms.Label
$aiCaution.Text='Important: the legacy Copilot policy is deprecated and does not reliably disable the newer Copilot app. Recall policy can delete existing snapshots. Paint and Notepad AI controls are machine-wide policies and are shown in the scan only; no elevation or machine-wide registry changes are attempted.'
$aiCaution.Location='20,220';$aiCaution.Size='820,58';$aiTab.Controls.Add($aiCaution)
$script:aiReportList=New-Object Windows.Forms.ListBox
$script:aiReportList.Location='20,290';$script:aiReportList.Size='820,235';$script:aiReportList.Anchor='Top,Bottom,Left,Right';$aiTab.Controls.Add($script:aiReportList)
[void](GetAIControlReport)

$storageTab=Tab 'Storage'
$storageIntro=New-Object Windows.Forms.Label
$storageIntro.Text='Review fixed-drive capacity, free space, Windows-reported disk type and provider-reported health. No files are deleted.'
$storageIntro.Location='20,12';$storageIntro.Size='820,42';$storageTab.Controls.Add($storageIntro)
$storageRefresh=Btn $storageTab 'Scan drives' 20 60 180;$storageRefresh.Add_Click({UpdateStorageHealthReport})
$script:storageUpdated=New-Object Windows.Forms.Label;$script:storageUpdated.Text='Not scanned yet';$script:storageUpdated.Location='220,68';$script:storageUpdated.Size='600,24';$storageTab.Controls.Add($script:storageUpdated)
$script:storageOutput=New-Object Windows.Forms.TextBox
$script:storageOutput.Multiline=$true;$script:storageOutput.ReadOnly=$true;$script:storageOutput.ScrollBars='Vertical'
$script:storageOutput.Font=New-Object Drawing.Font('Consolas',9)
$script:storageOutput.Location='20,115';$script:storageOutput.Size='820,430';$script:storageOutput.Anchor='Top,Bottom,Left,Right';$storageTab.Controls.Add($script:storageOutput)
UpdateStorageHealthReport

$maintenanceTab=Tab 'Maintenance'
$maintenanceIntro=New-Object Windows.Forms.Label
$maintenanceIntro.Text='Shortcuts to built-in Windows maintenance tools. Checks open in separate windows; nothing runs automatically at startup.'
$maintenanceIntro.Location='20,12';$maintenanceIntro.Size='820,42';$maintenanceTab.Controls.Add($maintenanceIntro)
$storageSettings=Btn $maintenanceTab 'Windows Storage settings' 20 70 230
$storageSettings.Add_Click({OpenMaintenancePage 'ms-settings:storagesense' 'Storage settings'})
$windowsUpdate=Btn $maintenanceTab 'Windows Update settings' 270 70 230
$windowsUpdate.Add_Click({OpenMaintenancePage 'ms-settings:windowsupdate' 'Windows Update'})
$diskCleanup=Btn $maintenanceTab 'Open Disk Cleanup' 520 70 200
$diskCleanup.Add_Click({OpenDiskCleanup})
$maintenanceNote=New-Object Windows.Forms.Label
$maintenanceNote.Text='Integrity checks (read-only): SFC VerifyOnly checks protected system files without repairing them. DISM CheckHealth checks whether component-store corruption has already been flagged. DISM ScanHealth performs a deeper scan and can take time.'
$maintenanceNote.Location='20,135';$maintenanceNote.Size='810,65';$maintenanceTab.Controls.Add($maintenanceNote)
$sfcVerify=Btn $maintenanceTab 'Run SFC verify-only' 20 220 220
$sfcVerify.Add_Click({StartMaintenanceCheck 'SFC Verify'})
$dismCheck=Btn $maintenanceTab 'DISM CheckHealth' 260 220 220
$dismCheck.Add_Click({StartMaintenanceCheck 'DISM Check'})
$dismScan=Btn $maintenanceTab 'DISM ScanHealth' 500 220 220
$dismScan.Add_Click({StartMaintenanceCheck 'DISM Scan'})
$maintenanceSafety=New-Object Windows.Forms.Label
$maintenanceSafety.Text='Each command asks for confirmation and requests elevation in a separate Command Prompt. These buttons do not run SFC /scannow, DISM /RestoreHealth, driver cleanup, registry cleaning, or automatic deletion. Read the output; close the command window when finished.'
$maintenanceSafety.Location='20,285';$maintenanceSafety.Size='810,85';$maintenanceTab.Controls.Add($maintenanceSafety)

$processTab=Tab 'Processes'
$processIntro=New-Object Windows.Forms.Label;$processIntro.Text='Inspect running processes, RAM use, CPU time, publisher and executable path. This tab is read-only; close applications normally. System and service processes are protected.';$processIntro.Location='20,15';$processIntro.Size='820,45';$processTab.Controls.Add($processIntro)
$processAnalyze=Btn $processTab 'Open process analyzer' 20 75 230;$processAnalyze.Add_Click({ShowProcessResourceAnalyzer})
$processNote=New-Object Windows.Forms.Label;$processNote.Text='RAM is a point-in-time working-set estimate. CPU seconds are cumulative since process start, not a live CPU percentage or proof of a bottleneck.';$processNote.Location='20,125';$processNote.Size='820,42';$processTab.Controls.Add($processNote)

$startup=Tab 'Startup'
$stIntro=New-Object Windows.Forms.Label;$stIntro.Text='Review apps configured to launch at sign-in. Disable/restore applies only to current-user Run entries; machine-wide and Startup-folder items are view-only.';$stIntro.Location='20,12';$stIntro.Size='820,42';$startup.Controls.Add($stIntro)
$stAnalyze=Btn $startup 'Analyze startup impact' 225 60 220;$stAnalyze.Add_Click({ShowStartupImpactAnalyzer})
$stRefresh=Btn $startup 'Refresh startup list' 20 60 190;$stRefresh.Add_Click({RefreshStartupList})
$script:startupList=New-Object Windows.Forms.ListBox;$script:startupList.Location='20,110';$script:startupList.Size='820,125';$script:startupList.Anchor='Top,Left,Right';$startup.Controls.Add($script:startupList)
$stDisable=Btn $startup 'Disable selected' 20 245 190;$stDisable.Add_Click({DisableSelectedStartup})
$script:disabledStartupList=New-Object Windows.Forms.ListBox;$script:disabledStartupList.Location='20,315';$script:disabledStartupList.Size='820,90';$script:disabledStartupList.Anchor='Top,Bottom,Left,Right';$startup.Controls.Add($script:disabledStartupList)
$stEnable=Btn $startup 'Re-enable selected' 20 420 190;$stEnable.Add_Click({EnableSelectedStartup})
$stNote=New-Object Windows.Forms.Label;$stNote.Text='No services are stopped, no tasks are deleted, and Windows security/update components are not touched.';$stNote.Location='230,425';$stNote.Size='600,30';$startup.Controls.Add($stNote)
$tasksTab=Tab 'Scheduled Tasks'
$taskIntro=New-Object Windows.Forms.Label;$taskIntro.Text='Review scheduled tasks. Microsoft tasks are protected and view-only; only third-party/custom tasks can be disabled. Disabling may affect updates or app maintenance.';$taskIntro.Location='20,12';$taskIntro.Size='820,42';$tasksTab.Controls.Add($taskIntro)
$taskRefresh=Btn $tasksTab 'Refresh task list' 20 60 190;$taskRefresh.Add_Click({RefreshTaskList})
$script:taskList=New-Object Windows.Forms.ListBox;$script:taskList.Location='20,110';$script:taskList.Size='820,125';$script:taskList.Anchor='Top,Left,Right';$tasksTab.Controls.Add($script:taskList)
$taskDisable=Btn $tasksTab 'Disable selected task' 20 245 210;$taskDisable.Add_Click({DisableSelectedTask})
$script:taskRecoveryList=New-Object Windows.Forms.ListBox;$script:taskRecoveryList.Location='20,315';$script:taskRecoveryList.Size='820,90';$script:taskRecoveryList.Anchor='Top,Bottom,Left,Right';$tasksTab.Controls.Add($script:taskRecoveryList)
$taskRestore=Btn $tasksTab 'Restore selected task' 20 420 210;$taskRestore.Add_Click({RestoreSelectedTask})
$taskNote=New-Object Windows.Forms.Label;$taskNote.Text='Only the enabled/disabled state is changed. Task definitions are not edited or deleted.';$taskNote.Location='250,425';$taskNote.Size='570,30';$tasksTab.Controls.Add($taskNote)

$powerTab=Tab 'Power Plan'
$powerIntro=New-Object Windows.Forms.Label;$powerIntro.Text='Choose an existing Windows power plan. The tool does not edit CPU boost, voltage, processor limits, or hidden power settings.';$powerIntro.Location='20,15';$powerIntro.Size='820,42';$powerTab.Controls.Add($powerIntro)
$powerRefresh=Btn $powerTab 'Refresh plans' 20 70 170;$powerRefresh.Add_Click({try{RefreshPowerPlans}catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Power plan scan failed')|Out-Null}})
$script:powerPlanList=New-Object Windows.Forms.ListBox;$script:powerPlanList.Location='20,125';$script:powerPlanList.Size='820,210';$script:powerPlanList.Anchor='Top,Bottom,Left,Right';$powerTab.Controls.Add($script:powerPlanList)
$powerApply=Btn $powerTab 'Activate selected plan' 20 355 210;$powerApply.Add_Click({SetSelectedPowerPlan})
$powerRestore=Btn $powerTab 'Restore previous plan' 245 355 210;$powerRestore.Add_Click({RestorePowerPlan})
$script:powerPlanStatus=New-Object Windows.Forms.Label;$script:powerPlanStatus.Text='Power plan inventory not loaded.';$script:powerPlanStatus.Location='20,415';$script:powerPlanStatus.Size='800,30';$powerTab.Controls.Add($script:powerPlanStatus)
$powerNote=New-Object Windows.Forms.Label;$powerNote.Text='A high-performance plan may increase heat, fan noise, and battery drain. Only existing plans are selected; the original active plan is saved before the first switch.';$powerNote.Location='20,450';$powerNote.Size='800,42';$powerTab.Controls.Add($powerNote)

$gamingSessionTab=Tab 'Gaming Session'
$gamingSessionIntro=New-Object Windows.Forms.Label
$gamingSessionIntro.Text='Start a reversible gaming session. The tool can switch only to an existing Windows power plan and records the original plan before making a change.'
$gamingSessionIntro.Location='20,15';$gamingSessionIntro.Size='820,48';$gamingSessionTab.Controls.Add($gamingSessionIntro)
$gamingSessionPlanLabel=New-Object Windows.Forms.Label
$gamingSessionPlanLabel.Text='Power plan for this session:'
$gamingSessionPlanLabel.Location='20,80';$gamingSessionPlanLabel.Size='240,22';$gamingSessionTab.Controls.Add($gamingSessionPlanLabel)
$script:gamingSessionPlan=New-Object Windows.Forms.ComboBox
$script:gamingSessionPlan.DropDownStyle='DropDownList';$script:gamingSessionPlan.Location='20,108';$script:gamingSessionPlan.Size='540,28';$gamingSessionTab.Controls.Add($script:gamingSessionPlan)
$script:gamingSessionStart=Btn $gamingSessionTab 'Start gaming session' 20 160 220
$script:gamingSessionStart.Add_Click({StartGamingSession})
$script:gamingSessionEnd=Btn $gamingSessionTab 'End and restore' 255 160 190
$script:gamingSessionEnd.Enabled=$false;$script:gamingSessionEnd.Add_Click({RestoreGamingSession})
$script:gamingSessionRecover=Btn $gamingSessionTab 'Recover previous session' 460 160 230
$script:gamingSessionRecover.Enabled=$false;$script:gamingSessionRecover.Add_Click({RestoreGamingSession})
$script:gamingSessionStatus=New-Object Windows.Forms.Label
$script:gamingSessionStatus.Text='Loading available power plans...'
$script:gamingSessionStatus.Location='20,215';$script:gamingSessionStatus.Size='820,55';$gamingSessionTab.Controls.Add($script:gamingSessionStatus)
$gamingSessionSafety=New-Object Windows.Forms.Label
$gamingSessionSafety.Text='This feature does not terminate apps, change process priority, disable Defender/Firewall/Windows Update, edit game files, alter CPU clocks or voltage, or promise higher FPS. High-performance plans can increase heat, fan noise and battery drain. If the app closes unexpectedly, the saved recovery button can restore the original plan next time.'
$gamingSessionSafety.Location='20,285';$gamingSessionSafety.Size='820,110';$gamingSessionTab.Controls.Add($gamingSessionSafety)
$script:gamingSessionActive=$false
RefreshGamingSessionPlans
$gamingSessionTab.Add_VisibleChanged({if($gamingSessionTab.Visible){try{RefreshGamingSessionPlans}catch{$script:gamingSessionStatus.Text=$_.Exception.Message}}})
$gaming=Tab 'Gaming'
$gl=New-Object Windows.Forms.Label;$gl.Text='Game process name (without .exe):';$gl.Location='20,20';$gl.Size='500,22';$gaming.Controls.Add($gl)
$script:game=New-Object Windows.Forms.TextBox;$script:game.Location='20,45';$script:game.Size='260,25';$gaming.Controls.Add($script:game)
$gpl=New-Object Windows.Forms.Label;$gpl.Text='Priority:';$gpl.Location='300,20';$gpl.Size='80,22';$gaming.Controls.Add($gpl)
$script:gamePriority=New-Object Windows.Forms.ComboBox;$script:gamePriority.DropDownStyle='DropDownList';$script:gamePriority.Items.AddRange([object[]]@('Normal','AboveNormal'));$script:gamePriority.SelectedItem='AboveNormal';$script:gamePriority.Location='300,45';$script:gamePriority.Size='150,25';$gaming.Controls.Add($script:gamePriority)
$foxholeProfile=Btn $gaming 'Load Foxhole profile' 20 90 200;$foxholeProfile.Add_Click({LoadFoxholeOptimizationProfile})
$gb=Btn $gaming 'Apply to running game' 235 90 200;$gb.Add_Click({GamePriority})
$gs=Btn $gaming 'Save / update profile' 450 90 200;$gs.Add_Click({SaveGameProfile})
$gr=Btn $gaming 'Restore changed priorities' 665 90 190;$gr.Add_Click({RestoreGamePriorities})
$script:gameProcessStatus=New-Object Windows.Forms.Label;$script:gameProcessStatus.Text='No matching game process currently detected.';$script:gameProcessStatus.Location='20,135';$script:gameProcessStatus.Size='800,55';$gaming.Controls.Add($script:gameProcessStatus)
$gResLabel=New-Object Windows.Forms.Label;$gResLabel.Text='Suggested resolution:';$gResLabel.Location='20,200';$gResLabel.Size='150,22';$gaming.Controls.Add($gResLabel)
$script:gameResolution=New-Object Windows.Forms.ComboBox;$script:gameResolution.DropDownStyle='DropDownList';$script:gameResolution.Items.AddRange([object[]]@('1280x720','1366x768','1600x900','Native / game default'));$script:gameResolution.SelectedItem='1280x720';$script:gameResolution.Location='20,225';$script:gameResolution.Size='190,25';$gaming.Controls.Add($script:gameResolution)
$gPresetLabel=New-Object Windows.Forms.Label;$gPresetLabel.Text='Graphics preset:';$gPresetLabel.Location='235,200';$gPresetLabel.Size='130,22';$gaming.Controls.Add($gPresetLabel)
$script:gameGraphicsPreset=New-Object Windows.Forms.ComboBox;$script:gameGraphicsPreset.DropDownStyle='DropDownList';$script:gameGraphicsPreset.Items.AddRange([object[]]@('Low','Balanced'));$script:gameGraphicsPreset.SelectedItem='Low';$script:gameGraphicsPreset.Location='235,225';$script:gameGraphicsPreset.Size='150,25';$gaming.Controls.Add($script:gameGraphicsPreset)
$gGuide=Btn $gaming 'Show graphics guide' 410 220 200;$gGuide.Add_Click({ShowGameGraphicsGuide})
$gDetect=Btn $gaming 'Detect running apps' 625 220 200;$gDetect.Add_Click({ShowDetectedGamesDialog})
$gFrameCapture=Btn $gaming 'Frame pacing capture' 690 290 170;$gFrameCapture.Add_Click({ShowFramePacingAnalyzer})
$gFrameHistory=Btn $gaming 'Frame pacing compare' 690 335 170;$gFrameHistory.Add_Click({ShowFramePacingComparison})
$gMonitor=Btn $gaming 'Performance monitor' 690 380 170;$gMonitor.Add_Click({ShowGamePerformanceMonitor})
$gHistory=Btn $gaming 'Performance history' 690 420 170;$gHistory.Add_Click({ShowGamePerformanceHistory})
$gAdvisor=Btn $gaming 'Optimization advisor' 690 460 170;$gAdvisor.Add_Click({ShowGameOptimizationAdvisor})
$gFrame=Btn $gaming 'Frame pacing analyzer' 20 510 190;$gFrame.Add_Click({ShowFramePacingAnalyzer})
$gFrameHistory=Btn $gaming 'Compare frame captures' 225 510 190;$gFrameHistory.Add_Click({ShowFramePacingComparison})
$gpl2=New-Object Windows.Forms.Label;$gpl2.Text='Saved game profiles:';$gpl2.Location='20,265';$gpl2.Size='300,22';$gaming.Controls.Add($gpl2)
$script:gameProfileList=New-Object Windows.Forms.ListBox;$script:gameProfileList.Location='20,290';$script:gameProfileList.Size='420,145';$script:gameProfileList.Anchor='Top,Left,Right';$gaming.Controls.Add($script:gameProfileList)
$script:gameProfileList.Add_SelectedIndexChanged({[void](SelectGameProfile)})
$gload=Btn $gaming 'Load selected' 465 290 180;$gload.Add_Click({[void](SelectGameProfile)})
$gdel=Btn $gaming 'Delete selected' 465 335 180;$gdel.Add_Click({DeleteGameProfile})
$grefresh=Btn $gaming 'Refresh profiles / process' 465 380 210;$grefresh.Add_Click({RefreshGameProfiles;RefreshGameProcessStatus})
$script:gameProfileStatus=New-Object Windows.Forms.Label;$script:gameProfileStatus.Text='Profiles apply only when you press Apply.';$script:gameProfileStatus.Location='20,438';$script:gameProfileStatus.Size='800,22';$gaming.Controls.Add($script:gameProfileStatus)
$gn=New-Object Windows.Forms.Label;$gn.Text='Detection lists visible app windows, not verified games. Select the correct process manually. Graphics settings remain recommendations; no game files are edited.';$gn.Location='20,462';$gn.Size='820,35';$gaming.Controls.Add($gn)
$script:gamePriorityRecovery=@{}
$script:gameProfiles=@()
$script:detectedGameCandidates=@()
RefreshGameProfiles
$script:gameMonitor=New-Object Windows.Forms.Timer;$script:gameMonitor.Interval=2500
$script:gameMonitor.Add_Tick({RefreshGameProcessStatus})
$script:gameMonitor.Start()
$gpuTab=Tab 'GPU Compatibility'
$gpuRefresh=Btn $gpuTab 'Refresh graphics report' 20 20 220;$gpuRefresh.Add_Click({RefreshGraphicsCompatibility})
$gpuHint=New-Object Windows.Forms.Label;$gpuHint.Text='Read-only adapter and driver checks plus conservative game-setting guidance. No driver, registry, clock, voltage or VRAM changes are made.';$gpuHint.Location='20,70';$gpuHint.Size='830,45';$gpuTab.Controls.Add($gpuHint)
$script:gpuOutput=New-Object Windows.Forms.TextBox;$script:gpuOutput.Multiline=$true;$script:gpuOutput.ReadOnly=$true;$script:gpuOutput.ScrollBars='Vertical';$script:gpuOutput.Font=New-Object Drawing.Font('Consolas',9);$script:gpuOutput.Location='20,125';$script:gpuOutput.Size='820,440';$script:gpuOutput.Anchor='Top,Bottom,Left,Right';$gpuTab.Controls.Add($script:gpuOutput)
RefreshGraphicsCompatibility
$deviceTab=Tab 'Driver & Device'
$deviceIntro=New-Object Windows.Forms.Label
$deviceIntro.Text='Read-only Plug-and-Play inventory: inspect device status, driver provider/version/date, INF and signature when Windows reports them. No driver changes are made.'
$deviceIntro.Location='20,12';$deviceIntro.Size='820,42';$deviceTab.Controls.Add($deviceIntro)
$deviceScan=Btn $deviceTab 'Scan devices and drivers' 20 60 230
$deviceScan.Add_Click({RefreshDeviceDriverReport})
$deviceManager=Btn $deviceTab 'Open Device Manager' 270 60 210
$deviceManager.Add_Click({OpenDeviceManager})
$deviceUpdate=Btn $deviceTab 'Windows Update' 500 60 190
$deviceUpdate.Add_Click({OpenMaintenancePage 'ms-settings:windowsupdate' 'Windows Update'})
$script:deviceStatus=New-Object Windows.Forms.Label
$script:deviceStatus.Text='Not scanned yet'
$script:deviceStatus.Location='20,108';$script:deviceStatus.Size='820,42';$deviceTab.Controls.Add($script:deviceStatus)
$script:deviceOutput=New-Object Windows.Forms.TextBox
$script:deviceOutput.Multiline=$true;$script:deviceOutput.ReadOnly=$true;$script:deviceOutput.ScrollBars='Vertical'
$script:deviceOutput.Font=New-Object Drawing.Font('Consolas',9)
$script:deviceOutput.Location='20,155';$script:deviceOutput.Size='820,390'
$script:deviceOutput.Anchor='Top,Bottom,Left,Right';$deviceTab.Controls.Add($script:deviceOutput)
RefreshDeviceDriverReport
$diagnostics=Tab 'Diagnose'
$db=Btn $diagnostics 'Run diagnostics' 20 20;$db.Add_Click({Diagnose})
$eb=Btn $diagnostics 'Export JSON' 215 20 180;$eb.Add_Click({ExportReport})
$bench=Btn $diagnostics 'Run quick benchmark' 410 20 190;$bench.Add_Click({RunBenchmark})
$baseline=Btn $diagnostics 'Save baseline' 615 20 180;$baseline.Add_Click({SaveBenchmarkBaseline})
$script:benchmarkOutput=New-Object Windows.Forms.TextBox;$script:benchmarkOutput.Multiline=$true;$script:benchmarkOutput.ReadOnly=$true;$script:benchmarkOutput.ScrollBars='Vertical';$script:benchmarkOutput.Font=New-Object Drawing.Font('Consolas',9);$script:benchmarkOutput.Location='20,75';$script:benchmarkOutput.Size='820,470';$script:benchmarkOutput.Anchor='Top,Bottom,Left,Right';$diagnostics.Controls.Add($script:benchmarkOutput)
$script:logBox=New-Object Windows.Forms.TextBox;$script:logBox.Multiline=$true;$script:logBox.ReadOnly=$true;$script:logBox.ScrollBars='Vertical';$script:logBox.Location='20,585';$script:logBox.Size='880,65';$script:logBox.Anchor='Bottom,Left,Right';$f.Controls.Add($script:logBox)
$scan.Add_Click({Diagnose});$full.Add_Click({Optimize});$export.Add_Click({ExportReport})
$f.Add_FormClosing({if($script:gameMonitor){$script:gameMonitor.Stop()};if($script:liveMonitorTimer){$script:liveMonitorTimer.Stop()};if($script:gamingSessionActive){RestoreGamingSession $true};RestoreGamePriorities})
Log 'Started. No system settings changed on launch.';RefreshBackupList;RefreshStartupList;RefreshTaskList;try{RefreshPowerPlans}catch{Log "Power plan inventory unavailable: $($_.Exception.Message)"};Diagnose;[void](ScanPrivacyFeatures);$script:loadingPrivacyToggles=$true;SyncPrivacyToggles;$script:loadingPrivacyToggles=$false
[void]$f.ShowDialog()
 -or [string]$data.Path -match '^HKLM:\\Software\\Policies\\WindowsNotepad
    $description="Restore [$($data.Name)] in $($data.Path)?"
    if($data.ValueExisted){$description += [Environment]::NewLine + "Previous value: $($data.Value) ($($data.Kind))"}
    else{$description += [Environment]::NewLine + 'The value did not exist before optimization and will be removed.'}
    $answer=[Windows.Forms.MessageBox]::Show($description + [Environment]::NewLine + [Environment]::NewLine + 'This restores only the selected entry.','Confirm restore',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning)
    if($answer -ne [Windows.Forms.DialogResult]::Yes){return}
    if([bool]$data.ValueExisted){
      if(-not (Test-Path -LiteralPath $data.Path)){New-Item -Path $data.Path -Force | Out-Null}
      $kind=[string]$data.Kind
      if($kind -notin @('String','ExpandString','Binary','DWord','MultiString','QWord')){
        throw "Unsupported saved registry type: $kind"
      }
      if(Test-Path -LiteralPath $data.Path){
        Remove-ItemProperty -LiteralPath $data.Path -Name $data.Name -ErrorAction SilentlyContinue
      }
      $restoreValue=$data.Value
      if($kind -eq 'Binary'){$restoreValue=[byte[]]$data.Value}
      if($kind -eq 'MultiString'){$restoreValue=[string[]]$data.Value}
      New-ItemProperty -LiteralPath $data.Path -Name $data.Name -PropertyType $kind -Value $restoreValue -Force | Out-Null
    }else{
      if(Test-Path -LiteralPath $data.Path){
        Remove-ItemProperty -LiteralPath $data.Path -Name $data.Name -ErrorAction SilentlyContinue
        if(-not [bool]$data.KeyExisted){
          $key=Get-Item -LiteralPath $data.Path
          if($key.GetValueNames().Count -eq 0 -and $key.GetSubKeyNames().Count -eq 0){
            Remove-Item -LiteralPath $data.Path -Force
          }
        }
      }
    }
    Log "Restored $($data.Path) [$($data.Name)] from $([IO.Path]::GetFileName($selected.Path))."
    [Windows.Forms.MessageBox]::Show('Selected setting restored. A sign-out or restart may be needed.','Restore complete')|Out-Null
    RefreshBackupList
  }catch{
    Log "Restore failed: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show("Restore failed:" + [Environment]::NewLine + $_.Exception.Message,'Restore error',[Windows.Forms.MessageBoxButtons]::OK,[Windows.Forms.MessageBoxIcon]::Error)|Out-Null
  }
}


function GetProcessSafetyClass([string]$name,[string]$path,[int]$processId,[int]$sessionId) {
  $n=$name.ToLowerInvariant();$p=([string]$path).ToLowerInvariant()
  if($processId -le 4 -or $n -in @('system','registry','secure system','memory compression','idle')){return [pscustomobject]@{Class='Protected system';Guidance='Do not close';CanClose=$false}}
  if($p -match '\\windows\\(system32|syswow64|winsxs)\\' -or $n -in @('csrss','wininit','winlogon','services','lsass','smss','svchost','dwm','fontdrvhost','sihost','explorer','audiodg','spoolsv')){return [pscustomobject]@{Class='Windows component';Guidance='Keep running; do not terminate';CanClose=$false}}
  if($sessionId -eq 0){return [pscustomobject]@{Class='Background / service session';Guidance='Do not close from this tool; identify its owner first';CanClose=$false}}
  if($p -match '\\program files( \(x86\))?\\|\\users\\'){return [pscustomobject]@{Class='User application';Guidance='Close normally from the application when you recognize it';CanClose=$true}}
  return [pscustomobject]@{Class='Unverified process';Guidance='Identify publisher and purpose before closing';CanClose=$false}
}
function GetProcessResourceSnapshot {
  $items=New-Object System.Collections.Generic.List[object]
  foreach($proc in @(Get-Process -ErrorAction SilentlyContinue)){
    try{
      $path='';$company='';$product='';$fileVersion=''
      try{$path=$proc.Path;if($path -and (Test-Path -LiteralPath $path -PathType Leaf)){$vi=(Get-Item -LiteralPath $path -ErrorAction Stop).VersionInfo;$company=[string]$vi.CompanyName;$product=[string]$vi.ProductName;$fileVersion=[string]$vi.FileVersion}}catch{}
      $cpuSeconds=$null;try{if($proc.CPU -ge 0){$cpuSeconds=[Math]::Round([double]$proc.CPU,1)}}catch{}
      $workingSetMB=[Math]::Round($proc.WorkingSet64/1MB,1)
      $privateMB=$null;try{$privateMB=[Math]::Round($proc.PrivateMemorySize64/1MB,1)}catch{}
      $classification=GetProcessSafetyClass -name $proc.ProcessName -path $path -processId $proc.Id -sessionId $proc.SessionId
      $items.Add([pscustomobject]@{Name=$proc.ProcessName;PID=$proc.Id;SessionId=$proc.SessionId;WorkingSetMB=$workingSetMB;PrivateMemoryMB=$privateMB;TotalCpuSeconds=$cpuSeconds;Threads=$proc.Threads.Count;Handles=$proc.HandleCount;Company=$company;Product=$product;Version=$fileVersion;Path=$path;Class=$classification.Class;Guidance=$classification.Guidance;CanCloseNormally=$classification.CanClose})
    }catch{}
  }
  return @($items.ToArray()|Sort-Object WorkingSetMB -Descending)
}
function ShowProcessResourceAnalyzer {
  $dialog=New-Object Windows.Forms.Form;$dialog.Text='Background process analyzer — read-only'
  $dialog.Size=New-Object Drawing.Size(1040,650);$dialog.StartPosition='CenterParent'
  $dialog.BackColor=[Drawing.Color]::FromArgb(29,35,45);$dialog.ForeColor=[Drawing.Color]::Gainsboro
  $intro=New-Object Windows.Forms.Label
  $intro.Text='Sorted by working-set RAM. CPU seconds are lifetime totals, not live CPU percentage. Protected Windows/service processes are never offered for termination.'
  $intro.Location='15,12';$intro.Size='990,40';$dialog.Controls.Add($intro)
  $refresh=New-Object Windows.Forms.Button;$refresh.Text='Refresh process list';$refresh.Location='15,58';$refresh.Size='180,32';$dialog.Controls.Add($refresh)
  $list=New-Object Windows.Forms.ListView;$list.Location='15,100';$list.Size='990,430';$list.View='Details';$list.FullRowSelect=$true;$list.GridLines=$true;$list.Anchor='Top,Bottom,Left,Right'
  foreach($col in @(@('Process',125),@('PID',60),@('RAM MB',80),@('Private MB',85),@('CPU sec total',95),@('Threads',65),@('Class',145),@('Guidance',300))){[void]$list.Columns.Add($col[0],[int]$col[1])}
  $dialog.Controls.Add($list)
  $detail=New-Object Windows.Forms.TextBox;$detail.Location='15,540';$detail.Size='990,45';$detail.Multiline=$true;$detail.ReadOnly=$true;$detail.ScrollBars='Vertical';$detail.Anchor='Bottom,Left,Right';$dialog.Controls.Add($detail)
  $close=New-Object Windows.Forms.Button;$close.Text='Close';$close.Location='870,590';$close.Size='135,32';$close.Anchor='Bottom,Right';$dialog.Controls.Add($close)
  $load={
    $list.BeginUpdate();$list.Items.Clear()
    foreach($item in @(GetProcessResourceSnapshot)){
      $cpu=if($null -ne $item.TotalCpuSeconds){[string]$item.TotalCpuSeconds}else{'N/A'}
      $priv=if($null -ne $item.PrivateMemoryMB){[string]$item.PrivateMemoryMB}else{'N/A'}
      $row=New-Object Windows.Forms.ListViewItem([string]$item.Name)
      foreach($v in @([string]$item.PID,[string]$item.WorkingSetMB,$priv,$cpu,[string]$item.Threads,[string]$item.Class,[string]$item.Guidance)){[void]$row.SubItems.Add($v)}
      $row.Tag=$item
      if(-not $item.CanCloseNormally){$row.ForeColor=[Drawing.Color]::DarkGray}
      [void]$list.Items.Add($row)
    }
    $list.EndUpdate()
  }
  $refresh.Add_Click($load)
  $list.Add_SelectedIndexChanged({if($list.SelectedItems.Count -gt 0){$v=$list.SelectedItems[0].Tag;$nl=[Environment]::NewLine;$detail.Text=('Publisher: '+$v.Company+' | Product: '+$v.Product+' | Version: '+$v.Version+$nl+'Path: '+$v.Path+$nl+'Session: '+$v.SessionId+' | Handles: '+$v.Handles+' | Private memory: '+$v.PrivateMemoryMB+' MB')}})
  $close.Add_Click({$dialog.Close()});&$load;[void]$dialog.ShowDialog($f)
}

function GetStartupEntries {
  $items=New-Object System.Collections.Generic.List[object]
  $userRun='HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
  $machineRun='HKLM:\Software\Microsoft\Windows\CurrentVersion\Run'
  foreach($path in @($userRun,$machineRun)){
    if(Test-Path -LiteralPath $path){
      $key=Get-Item -LiteralPath $path
      foreach($name in $key.GetValueNames()){
        try{
          $kind=$key.GetValueKind($name).ToString()
          $value=$key.GetValue($name,$null,'DoNotExpandEnvironmentNames')
          $scope=if($path -eq $userRun){'Current user - manageable'}else{'All users - view only'}
          $items.Add([pscustomobject]@{Name=$name;Command=[string]$value;Path=$path;Kind=$kind;Scope=$scope;CanManage=($path -eq $userRun)})
        }catch{Log "Could not inspect startup value $name : $($_.Exception.Message)"}
      }
    }
  }
  foreach($folder in @([Environment]::GetFolderPath('Startup'),[Environment]::GetFolderPath('CommonStartup'))){
    if(Test-Path -LiteralPath $folder){
      foreach($file in (Get-ChildItem -LiteralPath $folder -File -ErrorAction SilentlyContinue)){
        $scope=if($folder -eq [Environment]::GetFolderPath('Startup')){'Current user startup folder - view only'}else{'All users startup folder - view only'}
        $items.Add([pscustomobject]@{Name=$file.Name;Command=$file.FullName;Path=$folder;Kind='File';Scope=$scope;CanManage=$false})
      }
    }
  }
  return $items
}
function GetStartupImpactAnalysis {
  $entries=@(GetStartupEntries)
  $results=New-Object System.Collections.Generic.List[object]
  foreach($entry in $entries){
    $raw=[string]$entry.Command;$expanded=[Environment]::ExpandEnvironmentVariables($raw);$exe=$null
    if($expanded -match '^\s*"([^"]+\.exe)"'){$exe=$matches[1]}
    elseif($expanded -match '^\s*(.+?\.exe)(?:\s|$)'){$exe=$matches[1].Trim('"')}
    elseif($entry.Kind -eq 'File'){$exe=$expanded}
    $exists=$false;$publisher='Not identified';$product='';$version='';$signature='Not checked';$category='Unknown';$risk='Review manually'
    if($exe -and (Test-Path -LiteralPath $exe -PathType Leaf)){
      $exists=$true
      try{$file=Get-Item -LiteralPath $exe -ErrorAction Stop;$product=[string]$file.VersionInfo.ProductName;$version=[string]$file.VersionInfo.FileVersion;$publisher=[string]$file.VersionInfo.CompanyName
        $sig=Get-AuthenticodeSignature -FilePath $exe -ErrorAction SilentlyContinue
        if($sig){$signature=[string]$sig.Status;if($sig.SignerCertificate -and $sig.SignerCertificate.Subject){$publisher=$sig.SignerCertificate.Subject}}
      }catch{}
    }elseif($exe){$category='Missing target';$risk='Check stale path before deciding'}
    $identity=($entry.Name+' '+$raw+' '+$product+' '+$publisher)
    if($identity -match '(?i)defender|securityhealth|antimalware|windows security'){$category='Windows security';$risk='Keep enabled'}
    elseif($identity -match '(?i)intel|graphics|igfx|audio|realtek|touchpad|synaptics|hotkey|oem|firmware'){$category='Hardware / driver utility';$risk='Usually keep; verify device dependency'}
    elseif($identity -match '(?i)onedrive|cloud|sync|backup'){$category='Sync / backup';$risk='Keep if you rely on automatic sync or backup'}
    elseif($identity -match '(?i)update|updater|scheduler|helper'){$category='Updater / helper';$risk='Review update and maintenance purpose'}
    elseif($identity -match '(?i)teams|discord|steam|epic|spotify|adobe|zoom|skype|launcher'){$category='User application';$risk='Optional if you do not need it at sign-in'}
    if(-not $exists -and $exe){$risk='Stale or unavailable target; investigate before changing'}
    if(-not $exe){$risk='Command format not resolved; review manually'}
    $results.Add([pscustomobject]@{Name=$entry.Name;Scope=$entry.Scope;Command=$raw;Executable=$exe;TargetExists=$exists;Publisher=$publisher;Product=$product;Version=$version;Signature=$signature;Category=$category;Guidance=$risk;CanManage=$entry.CanManage})
  }
  return @($results.ToArray())
}
function ShowStartupImpactAnalyzer {
  $dialog=New-Object Windows.Forms.Form;$dialog.Text='Startup impact analyzer — read-only review'
  $dialog.Size=New-Object Drawing.Size(900,590);$dialog.StartPosition='CenterParent'
  $dialog.BackColor=[Drawing.Color]::FromArgb(29,35,45);$dialog.ForeColor=[Drawing.Color]::Gainsboro
  $intro=New-Object Windows.Forms.Label
  $intro.Text='Inspects startup targets, file metadata, publisher/signature where available, and likely purpose. Does not measure boot-time delay or per-app resource impact.'
  $intro.Location='15,12';$intro.Size='850,42';$dialog.Controls.Add($intro)
  $list=New-Object Windows.Forms.ListView;$list.Location='15,62';$list.Size='850,410'
  $list.View='Details';$list.FullRowSelect=$true;$list.GridLines=$true;$list.Anchor='Top,Bottom,Left,Right'
  foreach($col in @(@('Name',115),@('Scope',125),@('Category',115),@('Publisher',145),@('Target',120),@('Guidance',205))){[void]$list.Columns.Add($col[0],[int]$col[1])}
  $dialog.Controls.Add($list)
  $detail=New-Object Windows.Forms.TextBox;$detail.Location='15,480';$detail.Size='850,45';$detail.Multiline=$true;$detail.ReadOnly=$true;$detail.ScrollBars='Vertical';$detail.Anchor='Bottom,Left,Right';$dialog.Controls.Add($detail)
  $close=New-Object Windows.Forms.Button;$close.Text='Close';$close.Location='730,530';$close.Size='135,32';$close.Anchor='Bottom,Right';$dialog.Controls.Add($close)
  foreach($item in @(GetStartupImpactAnalysis)){
    $target=if($item.TargetExists){'Found'}elseif($item.Executable){'Missing'}else{'Unknown'}
    $row=New-Object Windows.Forms.ListViewItem([string]$item.Name)
    [void]$row.SubItems.Add([string]$item.Scope);[void]$row.SubItems.Add([string]$item.Category);[void]$row.SubItems.Add([string]$item.Publisher);[void]$row.SubItems.Add($target);[void]$row.SubItems.Add([string]$item.Guidance)
    $row.Tag=$item;[void]$list.Items.Add($row)
  }
  $list.Add_SelectedIndexChanged({if($list.SelectedItems.Count -gt 0){$v=$list.SelectedItems[0].Tag;$nl=[Environment]::NewLine;$detail.Text=('Command: '+$v.Command+$nl+'Executable: '+$v.Executable+' | Version: '+$v.Version+' | Signature: '+$v.Signature+' | Manageable: '+$v.CanManage)}})
  $close.Add_Click({$dialog.Close()});[void]$dialog.ShowDialog($f)
}

function RefreshStartupList {
  if(-not $script:startupList){return}
  $script:startupList.Items.Clear()
  $script:startupEntries=@(GetStartupEntries)
  foreach($entry in $script:startupEntries){
    $label="[{0}] {1} — {2}" -f $entry.Scope,$entry.Name,$entry.Command
    [void]$script:startupList.Items.Add($label)
  }
  $script:disabledStartupList.Items.Clear()
  $files=Get-ChildItem -LiteralPath $script:DisabledStartup -Filter '*.json' -File -ErrorAction SilentlyContinue
  foreach($file in $files){
    try{$data=Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json;[void]$script:disabledStartupList.Items.Add([pscustomobject]@{Label=$data.Name;Path=$file.FullName})}catch{}
  }
  $script:disabledStartupList.DisplayMember='Label'
}
function DisableSelectedStartup {
  $index=$script:startupList.SelectedIndex
  if($index -lt 0 -or $index -ge $script:startupEntries.Count){return}
  $entry=$script:startupEntries[$index]
  if(-not $entry.CanManage){[Windows.Forms.MessageBox]::Show('This entry is machine-wide or in a startup folder. It is listed for visibility but is not changed by this tool.','View only')|Out-Null;return}
  $message="Disable this per-user startup entry?" + [Environment]::NewLine + [Environment]::NewLine + $entry.Name + [Environment]::NewLine + $entry.Command + [Environment]::NewLine + [Environment]::NewLine + 'A restorable backup will be saved first.'
  $answer=[Windows.Forms.MessageBox]::Show($message,'Disable startup item',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning)
  if($answer -ne [Windows.Forms.DialogResult]::Yes){return}
  try{
    $file=Join-Path $script:DisabledStartup ("startup-{0}.json" -f [guid]::NewGuid().ToString())
    [pscustomobject]@{Name=$entry.Name;Path=$entry.Path;Value=$entry.Command;Kind=$entry.Kind;DisabledAt=(Get-Date).ToString('o')} | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $file -Encoding UTF8
    Remove-ItemProperty -LiteralPath $entry.Path -Name $entry.Name -ErrorAction Stop
    Log "Disabled per-user startup entry '$($entry.Name)'; recovery=$file"
    RefreshStartupList
  }catch{
    Log "Startup disable failed: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Startup change failed')|Out-Null
  }
}
function EnableSelectedStartup {
  $selected=$script:disabledStartupList.SelectedItem
  if(-not $selected){return}
  try{
    $data=Get-Content -LiteralPath $selected.Path -Raw | ConvertFrom-Json
    if([string]$data.Path -ne 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'){throw 'The saved entry is not an approved per-user startup setting.'}
    $answer=[Windows.Forms.MessageBox]::Show("Re-enable '$($data.Name)' at sign-in?",'Enable startup item',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question)
    if($answer -ne [Windows.Forms.DialogResult]::Yes){return}
    if(-not (Test-Path -LiteralPath $data.Path)){New-Item -Path $data.Path -Force|Out-Null}
    elseif((Get-Item -LiteralPath $data.Path).GetValueNames() -contains [string]$data.Name){throw 'A startup entry with this name already exists. It was left unchanged to avoid overwriting it.'}
    $kind=[string]$data.Kind
    if($kind -notin @('String','ExpandString')){throw "Unsupported startup value type: $kind"}
    New-ItemProperty -LiteralPath $data.Path -Name ([string]$data.Name) -PropertyType $kind -Value ([string]$data.Value) -Force|Out-Null
    Remove-Item -LiteralPath $selected.Path -Force
    Log "Re-enabled per-user startup entry '$($data.Name)'."
    RefreshStartupList
  }catch{
    Log "Startup restore failed: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Startup restore failed')|Out-Null
  }
}

function GetScheduledTaskEntries {
  $items=New-Object System.Collections.Generic.List[object]
  try{$tasks=Get-ScheduledTask -ErrorAction Stop}catch{Log "Scheduled Tasks module unavailable: $($_.Exception.Message)";return $items}
  foreach($task in $tasks){
    $path=[string]$task.TaskPath
    $author=[string]$task.Author
    $isMicrosoft=($path -like '\Microsoft\*') -or ($author -match 'Microsoft')
    $enabled=[bool]$task.Settings.Enabled
    $scope=if($isMicrosoft){'Microsoft - view only'}else{'Third-party/custom task'}
    $items.Add([pscustomobject]@{Name=[string]$task.TaskName;Path=$path;Author=$author;Enabled=$enabled;Scope=$scope;CanManage=(-not $isMicrosoft)})
  }
  return $items
}
function RefreshTaskList {
  if(-not $script:taskList){return}
  $script:taskList.Items.Clear()
  $script:taskEntries=@(GetScheduledTaskEntries)
  foreach($entry in $script:taskEntries){
    $state=if($entry.Enabled){'Enabled'}else{'Disabled'}
    $label="[{0} | {1}] {2}{3}" -f $entry.Scope,$state,$entry.Path,$entry.Name
    [void]$script:taskList.Items.Add($label)
  }
  $script:taskRecoveryList.Items.Clear()
  $files=Get-ChildItem -LiteralPath $script:TaskRecovery -Filter '*.json' -File -ErrorAction SilentlyContinue
  foreach($file in $files){
    try{$data=Get-Content -LiteralPath $file.FullName -Raw|ConvertFrom-Json;[void]$script:taskRecoveryList.Items.Add([pscustomobject]@{Label=("$($data.TaskPath)$($data.TaskName) (restore prior state)");Path=$file.FullName})}catch{}
  }
  $script:taskRecoveryList.DisplayMember='Label'
}
function DisableSelectedTask {
  $index=$script:taskList.SelectedIndex
  if($index -lt 0 -or $index -ge $script:taskEntries.Count){return}
  $entry=$script:taskEntries[$index]
  if(-not $entry.CanManage){[Windows.Forms.MessageBox]::Show('Microsoft-authored or Microsoft-path tasks are view-only.','Protected task')|Out-Null;return}
  if(-not $entry.Enabled){[Windows.Forms.MessageBox]::Show('This task is already disabled.','No change needed')|Out-Null;return}
  $message="Disable this third-party/custom scheduled task?" + [Environment]::NewLine + [Environment]::NewLine + $entry.Path + $entry.Name + [Environment]::NewLine + "Author: " + $entry.Author + [Environment]::NewLine + [Environment]::NewLine + 'A recovery record will be saved first. This may stop an application from updating or running maintenance.'
  $answer=[Windows.Forms.MessageBox]::Show($message,'Disable scheduled task',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning)
  if($answer -ne [Windows.Forms.DialogResult]::Yes){return}
  try{
    $file=Join-Path $script:TaskRecovery ("task-{0}.json" -f [guid]::NewGuid().ToString())
    [pscustomobject]@{TaskName=$entry.Name;TaskPath=$entry.Path;Author=$entry.Author;WasEnabled=$entry.Enabled;RecordedAt=(Get-Date).ToString('o')} | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $file -Encoding UTF8
    Disable-ScheduledTask -TaskName $entry.Name -TaskPath $entry.Path -ErrorAction Stop|Out-Null
    Log "Disabled scheduled task $($entry.Path)$($entry.Name); recovery=$file"
    RefreshTaskList
  }catch{
    Log "Scheduled task disable failed: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Task change failed')|Out-Null
  }
}
function RestoreSelectedTask {
  $selected=$script:taskRecoveryList.SelectedItem
  if(-not $selected){return}
  try{
    $data=Get-Content -LiteralPath $selected.Path -Raw|ConvertFrom-Json
    if([bool]$data.WasEnabled -ne $true){throw 'This recovery record does not authorize enabling the task.'}
    if(([string]$data.TaskPath -like '\Microsoft\*') -or ([string]$data.Author -match 'Microsoft')){throw 'Microsoft-authored or Microsoft-path tasks are protected and cannot be restored through this manager.'}
    $message="Restore the task to its previous enabled state?" + [Environment]::NewLine + [Environment]::NewLine + [string]$data.TaskPath + [string]$data.TaskName
    $answer=[Windows.Forms.MessageBox]::Show($message,'Restore scheduled task',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question)
    if($answer -ne [Windows.Forms.DialogResult]::Yes){return}
    $task=Get-ScheduledTask -TaskName ([string]$data.TaskName) -TaskPath ([string]$data.TaskPath) -ErrorAction Stop
    if(-not $task){throw 'The original task no longer exists. It was not recreated.'}
    Enable-ScheduledTask -TaskName ([string]$data.TaskName) -TaskPath ([string]$data.TaskPath) -ErrorAction Stop|Out-Null
    Remove-Item -LiteralPath $selected.Path -Force
    Log "Restored scheduled task $($data.TaskPath)$($data.TaskName) to enabled state."
    RefreshTaskList
  }catch{
    Log "Scheduled task restore failed: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Task restore failed')|Out-Null
  }
}

function GetRegistrySettingStatus([string]$path,[string]$name) {
  try {
    if(-not (Test-Path -LiteralPath $path)){return 'Not configured'}
    $key=Get-Item -LiteralPath $path
    if($key.GetValueNames() -notcontains $name){return 'Not configured'}
    return [string]$key.GetValue($name)
  } catch { return 'Could not inspect' }
}
function ScanPrivacyFeatures {
  $items=New-Object System.Collections.Generic.List[object]
  $os=Get-CimInstance Win32_OperatingSystem
  $build=[int]$os.BuildNumber
  $items.Add([pscustomobject]@{Feature='Windows build';Status="$($os.Caption) | build $build";Detail='Read-only OS identification.'})
  $items.Add([pscustomobject]@{Feature='Advertising ID';Status=(GetRegistrySettingStatus 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled');Detail='Per-user preference. 0 usually means disabled; not configured means Windows default may apply.'})
  $items.Add([pscustomobject]@{Feature='Tailored experiences';Status=(GetRegistrySettingStatus 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy' 'TailoredExperiencesWithDiagnosticDataEnabled');Detail='Per-user preference. 0 usually means disabled; not configured means Windows default may apply.'})
  $items.Add([pscustomobject]@{Feature='Consumer content suggestions';Status=(GetRegistrySettingStatus 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SubscribedContent-338389Enabled');Detail='One content-suggestion preference only; this is not a complete telemetry switch.'})
  $items.Add([pscustomobject]@{Feature='Windows tips';Status=(GetRegistrySettingStatus 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SoftLandingEnabled');Detail='Per-user Windows tips and suggestion experience preference; availability varies by Windows build.'})
  $items.Add([pscustomobject]@{Feature='Suggested app installs';Status=(GetRegistrySettingStatus 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SilentInstalledAppsEnabled');Detail='Per-user preference related to silently installing suggested apps; does not uninstall existing apps.'})
  $items.Add([pscustomobject]@{Feature='Settings suggestions';Status=(GetRegistrySettingStatus 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'SystemPaneSuggestionsEnabled');Detail='Per-user Settings suggestions preference; exact surfaces vary by Windows version.'})
  $copilot='Package not detected'
  try {
    $pkg=Get-AppxPackage -Name '*Copilot*' -ErrorAction SilentlyContinue | Select-Object -First 1
    if($pkg){$copilot="Package detected: $($pkg.Name)"} 
  } catch {$copilot='Package query unavailable'}
  $items.Add([pscustomobject]@{Feature='Copilot app';Status=$copilot;Detail='Presence check only. Does not establish whether Copilot is enabled, signed in, or running.'})
  $widgets='Package not detected'
  try {
    $pkg=Get-AppxPackage -Name 'MicrosoftWindows.Client.WebExperience' -ErrorAction SilentlyContinue | Select-Object -First 1
    if($pkg){$widgets="Package detected: $($pkg.Name)"} 
  } catch {$widgets='Package query unavailable'}
  $items.Add([pscustomobject]@{Feature='Windows Web Experience / Widgets';Status=$widgets;Detail='Package presence check only; no package removal or task disabling.'})
  $npu='No NPU device name detected'
  try {
    $device=Get-CimInstance Win32_PnPEntity -ErrorAction Stop | Where-Object {$_.Name -match 'Neural Processing|NPU|AI Accelerator'} | Select-Object -First 1
    if($device){$npu="Possible NPU: $($device.Name)"}
  } catch {$npu='Device query unavailable'}
  $items.Add([pscustomobject]@{Feature='NPU / Recall hardware prerequisite';Status=$npu;Detail='Name-based hardware hint only. This does not determine Recall eligibility or feature state.'})
  $items.Add([pscustomobject]@{Feature='Recall';Status='Not changed or conclusively assessed';Detail='Eligibility depends on supported hardware, Windows edition/build, region, and rollout. This scan deliberately avoids guessing from a registry key.'})
  $script:privacyReport=$items
  if($script:featureList){
    $script:featureList.Items.Clear()
    foreach($item in $items){
      $line="{0}  |  {1}" -f $item.Feature,$item.Status
      $script:featureList.Items.Add($line) | Out-Null
    }
  }
  Log "Read-only privacy and optional-feature scan completed (Windows build $build). No settings changed."
  return $items
}


function ApplyPrivacyToggle([string]$feature,[bool]$enabled) {
  $settings=@{
    'Advertising ID'=@{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo';Name='Enabled';Value=0}
    'Tailored experiences'=@{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy';Name='TailoredExperiencesWithDiagnosticDataEnabled';Value=0}
    'Content suggestions'=@{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager';Name='SubscribedContent-338389Enabled';Value=0}
    'Windows tips'=@{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager';Name='SoftLandingEnabled';Value=0}
    'Suggested app installs'=@{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager';Name='SilentInstalledAppsEnabled';Value=0}
    'Settings suggestions'=@{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced';Name='SystemPaneSuggestionsEnabled';Value=0}
    'Widgets icon'=@{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced';Name='TaskbarDa';Value=0}
    'Copilot policy'=@{Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot';Name='TurnOffWindowsCopilot';Value=1}
  }
  if(-not $settings.ContainsKey($feature)){throw "Unknown privacy setting: $feature"}
  $item=$settings[$feature]
  $value=if($enabled){[int]$item.Value}else{[int](1-$item.Value)}
  $description=switch($feature){
    'Advertising ID' {if($enabled){'Disable per-user advertising ID'}else{'Allow per-user advertising ID preference'}}
    'Tailored experiences' {if($enabled){'Disable tailored experiences preference'}else{'Allow tailored experiences preference'}}
    'Content suggestions' {if($enabled){'Disable selected consumer content suggestions'}else{'Allow selected consumer content suggestions'}}
    'Windows tips' {if($enabled){'Disable the per-user Windows tips preference'}else{'Allow the per-user Windows tips preference'}}
    'Suggested app installs' {if($enabled){'Disable the per-user suggested app installation preference'}else{'Allow the per-user suggested app installation preference'}}
    'Settings suggestions' {if($enabled){'Disable per-user Settings suggestions'}else{'Allow per-user Settings suggestions'}}
    'Widgets icon' {if($enabled){'Hide Widgets taskbar icon'}else{'Show Widgets taskbar icon'}}
    'Copilot policy' {if($enabled){'Set per-user policy to turn off Windows Copilot where supported'}else{'Remove this per-user Copilot policy override'}}
  }
  $answer=[Windows.Forms.MessageBox]::Show($description + [Environment]::NewLine + [Environment]::NewLine + 'A backup will be saved before changing the registry. Continue?',$feature,[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question)
  if($answer -ne [Windows.Forms.DialogResult]::Yes){return $false}
  if($feature -eq 'Copilot policy' -and -not $enabled){
    # Restore policy absence only when no prior snapshot exists is not safe; use the regular reversible writer for the default value.
  }
  SetDwordReversible $item.Path $item.Name $value
  if($feature -eq 'Widgets icon'){
    Log 'Widgets toggle controls taskbar icon visibility only; it does not uninstall or stop the Widgets package.'
  }
  if($feature -eq 'Copilot policy'){
    Log 'Copilot policy may be ignored on some Windows editions/builds and does not uninstall the Copilot app.'
  }
  return $true
}
function SyncPrivacyToggles {
  if(-not $script:privacyToggles){return}
  $map=@{
    'Advertising ID'=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo','Enabled',0)
    'Tailored experiences'=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy','TailoredExperiencesWithDiagnosticDataEnabled',0)
    'Content suggestions'=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager','SubscribedContent-338389Enabled',0)
    'Windows tips'=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager','SoftLandingEnabled',0)
    'Suggested app installs'=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager','SilentInstalledAppsEnabled',0)
    'Settings suggestions'=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced','SystemPaneSuggestionsEnabled',0)
    'Widgets icon'=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced','TaskbarDa',0)
    'Copilot policy'=@('HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot','TurnOffWindowsCopilot',1)
  }
  foreach($feature in $map.Keys){
    $entry=$map[$feature]
    $raw=GetRegistrySettingStatus $entry[0] $entry[1]
    $control=$script:privacyToggles[$feature]
    $control.Checked=($raw -ne 'Not configured' -and [string]$raw -eq [string]$entry[2])
  }
}

function Optimize {
  $items=@(
    @{Title='Disable per-user advertising ID';Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo';Name='Enabled';Value=0},
    @{Title='Disable tailored experiences';Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy';Name='TailoredExperiencesWithDiagnosticDataEnabled';Value=0},
    @{Title='Reduce consumer content suggestions';Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager';Name='SubscribedContent-338389Enabled';Value=0},
    @{Title='Disable Windows tips preference';Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager';Name='SoftLandingEnabled';Value=0},
    @{Title='Disable suggested app installation preference';Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager';Name='SilentInstalledAppsEnabled';Value=0},
    @{Title='Disable Settings suggestions';Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced';Name='SystemPaneSuggestionsEnabled';Value=0}
  )
  $summary=($items | ForEach-Object {$_.Title}) -join [Environment]::NewLine
  $msg="The following reversible per-user settings will be changed:" + [Environment]::NewLine + $summary + [Environment]::NewLine + [Environment]::NewLine + 'This first release preserves Defender, Firewall, Windows Update, and essential services. Continue?'
  $answer=[Windows.Forms.MessageBox]::Show($msg,'Review full optimization',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question)
  if($answer -ne [Windows.Forms.DialogResult]::Yes){Log 'Optimization cancelled.';return}
  foreach($i in $items){SetDwordReversible $i.Path $i.Name $i.Value}
  SyncPrivacyToggles
  [void](ScanPrivacyFeatures)
  Log 'Initial safe optimization completed; sign-out or restart may be required.'
  RefreshBackupList
  [Windows.Forms.MessageBox]::Show('Selected settings applied. Backups and logs are in ' + $Root,'UHD 620 Overdrive') | Out-Null
}

function GetAIControlReport {
  $rows=New-Object System.Collections.Generic.List[object]
  $definitions=@(
    @{Feature='Windows Copilot (legacy policy)';Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot';Name='TurnOffWindowsCopilot';Scope='User';Detail='Legacy policy is deprecated and does not reliably control the newer Copilot app experience.'},
    @{Feature='Click to Do';Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsAI';Name='DisableClickToDo';Scope='User';Detail='Windows AI policy; availability depends on Windows 11 build and supported feature rollout.'},
    @{Feature='Recall snapshot saving';Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsAI';Name='DisableAIDataAnalysis';Scope='User';Detail='Disables saving snapshots for Recall. Applying this policy can delete snapshots already saved by Recall.'},
    @{Feature='Paint Cocreator';Path='HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\Paint';Name='DisableCocreator';Scope='Device';Detail='Device-level policy. This app reports it but does not change machine-wide policy.'},
    @{Feature='Paint Generative Fill';Path='HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\Paint';Name='DisableGenerativeFill';Scope='Device';Detail='Device-level policy. This app reports it but does not change machine-wide policy.'},
    @{Feature='Paint Image Creator';Path='HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\Paint';Name='DisableImageCreator';Scope='Device';Detail='Device-level policy. This app reports it but does not change machine-wide policy.'},
    @{Feature='Notepad AI';Path='HKLM:\Software\Policies\WindowsNotepad';Name='DisableAIFeatures';Scope='Device';Detail='Machine-wide Notepad policy; this app reports it but does not change machine-wide policy.'}
  )
  foreach($item in $definitions){
    $raw=GetRegistrySettingStatus $item.Path $item.Name
    $status=if($raw -eq 'Not configured'){'Not configured'}elseif($raw -eq 'Could not inspect'){'Could not inspect'}elseif([string]$raw -eq '1'){'Disabled by policy'}else{'Policy value: ' + [string]$raw}
    $rows.Add([pscustomobject]@{Feature=$item.Feature;Status=$status;Scope=$item.Scope;Detail=$item.Detail;Path=$item.Path;Name=$item.Name})
  }
  foreach($appName in @('*Copilot*','*Recall*')){
    try{
      $packages=@(Get-AppxPackage -Name $appName -ErrorAction Stop)
      if($packages.Count -gt 0){
        foreach($pkg in $packages){$rows.Add([pscustomobject]@{Feature='Installed package';Status='Detected: ' + $pkg.Name;Scope='Inventory';Detail='Package presence only. This does not prove the feature is active or running.';Path='';Name=''})}
      }else{$rows.Add([pscustomobject]@{Feature='Package search ' + $appName;Status='No current-user package detected';Scope='Inventory';Detail='This does not rule out machine-wide installation, web experiences, or other AI applications.';Path='';Name=''})}
    }catch{$rows.Add([pscustomobject]@{Feature='Package search ' + $appName;Status='Query unavailable';Scope='Inventory';Detail=$_.Exception.Message;Path='';Name=''})}
  }
  $script:aiControlReport=$rows
  if($script:aiReportList){
    $script:aiReportList.Items.Clear()
    foreach($row in $rows){[void]$script:aiReportList.Items.Add(('{0} | {1} | {2}' -f $row.Feature,$row.Status,$row.Scope))}
  }
  Log 'AI feature and policy inventory completed; no settings changed.'
  return $rows
}
function SyncAIToggles {
  if(-not $script:aiToggles){return}
  $map=@{
    'Windows Copilot (legacy policy)'=@('HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot','TurnOffWindowsCopilot')
    'Click to Do'=@('HKCU:\Software\Policies\Microsoft\Windows\WindowsAI','DisableClickToDo')
    'Recall snapshot saving'=@('HKCU:\Software\Policies\Microsoft\Windows\WindowsAI','DisableAIDataAnalysis')
  }
  foreach($feature in $map.Keys){
    $entry=$map[$feature]
    $raw=GetRegistrySettingStatus $entry[0] $entry[1]
    $script:aiToggles[$feature].Checked=($raw -ne 'Not configured' -and [string]$raw -eq '1')
  }
}
function ApplyAIToggle([string]$feature,[bool]$enabled) {
  $settings=@{
    'Windows Copilot (legacy policy)'=@{Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot';Name='TurnOffWindowsCopilot';Value=1}
    'Click to Do'=@{Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsAI';Name='DisableClickToDo';Value=1}
    'Recall snapshot saving'=@{Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsAI';Name='DisableAIDataAnalysis';Value=1}
  }
  if(-not $settings.ContainsKey($feature)){throw "Unknown AI control: $feature"}
  $item=$settings[$feature]
  $value=if($enabled){[int]$item.Value}else{0}
  $description=switch($feature){
    'Windows Copilot (legacy policy)' {if($enabled){'Apply the legacy per-user Windows Copilot disable policy. Microsoft marks this policy deprecated; it may not control the newer Copilot app.'}else{'Set the legacy Windows Copilot policy to its default enabled/not-configured value.'}}
    'Click to Do' {if($enabled){'Disable Click to Do through the supported per-user Windows AI policy, where available.'}else{'Set the Click to Do policy to its default enabled/not-configured value.'}}
    'Recall snapshot saving' {if($enabled){'Disable saving snapshots for Recall. IMPORTANT: Microsoft documents that applying this policy can delete snapshots already saved by Recall.'}else{'Allow the user choice for Recall snapshot saving again. This does not enable Recall by itself.'}}
  }
  $answer=[Windows.Forms.MessageBox]::Show($description + [Environment]::NewLine + [Environment]::NewLine + 'A registry backup will be saved before changing this setting. Continue?',$feature,[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning)
  if($answer -ne [Windows.Forms.DialogResult]::Yes){return $false}
  SetDwordReversible $item.Path $item.Name $value
  SyncAIToggles
  [void](GetAIControlReport)
  return $true
}

function GetGameProfiles {
  if(-not (Test-Path -LiteralPath $script:GameProfilesFile)){return @()}
  try{
    $data=Get-Content -LiteralPath $script:GameProfilesFile -Raw|ConvertFrom-Json
    if($null -eq $data){return @()}
    return @($data|Where-Object {$_.ProcessName -match '^[A-Za-z0-9_.-]+$' -and $_.PriorityClass -in @('Normal','AboveNormal')})
  }catch{Log "Game profile file could not be read: $($_.Exception.Message)";return @()}
}
function SaveGameProfiles($profiles) {
  $profiles|ConvertTo-Json -Depth 4|Set-Content -LiteralPath $script:GameProfilesFile -Encoding UTF8
}
function RefreshGameProfiles {
  if(-not $script:gameProfileList){return}
  $script:gameProfileList.Items.Clear()
  $script:gameProfiles=@(GetGameProfiles)
  foreach($profile in $script:gameProfiles){
    $resolution=if($profile.Resolution){$profile.Resolution}else{'Native / game default'}
    $preset=if($profile.GraphicsPreset){$profile.GraphicsPreset}else{'Balanced'}
    [void]$script:gameProfileList.Items.Add("$($profile.ProcessName) — $($profile.PriorityClass) — $resolution / $preset")
  }
  $script:gameProfileStatus.Text="Saved profiles: $($script:gameProfiles.Count). Profiles apply only when you press Apply."
}
function SaveGameProfile {
  $name=[IO.Path]::GetFileNameWithoutExtension($script:game.Text.Trim())
  if($name -notmatch '^[A-Za-z0-9_.-]+$'){[Windows.Forms.MessageBox]::Show('Enter a valid game process name, without .exe.','Game profile')|Out-Null;return}
  $priority=[string]$script:gamePriority.SelectedItem
  if($priority -notin @('Normal','AboveNormal')){$priority='AboveNormal'}
  $resolution=[string]$script:gameResolution.SelectedItem
  if($resolution -notin @('1280x720','1366x768','1600x900','Native / game default')){$resolution='1280x720'}
  $preset=[string]$script:gameGraphicsPreset.SelectedItem
  if($preset -notin @('Low','Balanced')){$preset='Low'}
  $profiles=@(GetGameProfiles|Where-Object {$_.ProcessName -ine $name})
  $profiles+= [pscustomobject]@{ProcessName=$name;PriorityClass=$priority;Resolution=$resolution;GraphicsPreset=$preset}
  SaveGameProfiles $profiles
  RefreshGameProfiles
  Log "Saved game profile for $name ($priority; $resolution; $preset graphics guidance)."
}
function LoadFoxholeOptimizationProfile {
  $script:game.Text='Foxhole'
  $script:gamePriority.SelectedItem='Normal'
  $script:gameResolution.SelectedItem='1280x720'
  $script:gameGraphicsPreset.SelectedItem='Low'
  SaveGameProfile
  $script:gameProfileStatus.Text='Foxhole starter profile saved. Use Detect running apps while the game is open to confirm its executable name.'
  Log 'Loaded Foxhole starter profile: 1280x720, Low graphics guidance, Normal process priority.'
}
function SelectGameProfile {
  $index=$script:gameProfileList.SelectedIndex
  if($index -lt 0 -or $index -ge $script:gameProfiles.Count){return $false}
  $profile=$script:gameProfiles[$index]
  $script:game.Text=$profile.ProcessName
  $script:gamePriority.SelectedItem=$profile.PriorityClass
  $resolution=if($profile.Resolution){[string]$profile.Resolution}else{'1280x720'}
  if($script:gameResolution.Items.Contains($resolution)){$script:gameResolution.SelectedItem=$resolution}else{$script:gameResolution.SelectedItem='1280x720'}
  $preset=if($profile.GraphicsPreset){[string]$profile.GraphicsPreset}else{'Low'}
  if($script:gameGraphicsPreset.Items.Contains($preset)){$script:gameGraphicsPreset.SelectedItem=$preset}else{$script:gameGraphicsPreset.SelectedItem='Low'}
  return $true
}
function GetVisibleGameCandidates {
  $excluded=@('explorer','searchhost','startmenuexperiencehost','shellexperiencehost','textinputhost','applicationframehost','systemsettings','taskmgr','uhd620-overdrive')
  $ownPid=$PID
  return @(Get-Process -ErrorAction SilentlyContinue|Where-Object {
    $_.Id -ne $ownPid -and $_.MainWindowHandle -ne 0 -and
    -not [string]::IsNullOrWhiteSpace($_.MainWindowTitle) -and
    $_.ProcessName -notin $excluded
  }|Sort-Object ProcessName,Id)
}
function RefreshDetectedGames {
  if(-not $script:detectedGameList){return}
  $script:detectedGameList.Items.Clear()
  $script:detectedGameCandidates=@(GetVisibleGameCandidates)
  foreach($candidate in $script:detectedGameCandidates){
    [void]$script:detectedGameList.Items.Add("$($candidate.ProcessName) (PID $($candidate.Id)) — $($candidate.MainWindowTitle)")
  }
  if($script:detectedGameStatus){$script:detectedGameStatus.Text="Found $($script:detectedGameCandidates.Count) visible application window(s). Detection is heuristic; select the correct game."}
}
function UseDetectedGame {
  $index=$script:detectedGameList.SelectedIndex
  if($index -lt 0 -or $index -ge $script:detectedGameCandidates.Count){
    [Windows.Forms.MessageBox]::Show('Select a detected application first.','Game detection')|Out-Null
    return
  }
  $candidate=$script:detectedGameCandidates[$index]
  $script:game.Text=$candidate.ProcessName
  $profileIndex=-1
  for($i=0;$i -lt $script:gameProfiles.Count;$i++){
    if($script:gameProfiles[$i].ProcessName -ieq $candidate.ProcessName){$profileIndex=$i;break}
  }
  if($profileIndex -ge 0){
    $script:gameProfileList.SelectedIndex=$profileIndex
    [void](SelectGameProfile)
    Log "Detected $($candidate.ProcessName); loaded its saved game profile."
  }else{
    Log "Detected $($candidate.ProcessName). No saved profile exists yet; choose settings and save a profile."
  }
  RefreshGameProcessStatus
  return $true
}
function ShowDetectedGamesDialog {
  $dialog=New-Object Windows.Forms.Form
  $script:detectedDialog=$dialog
  $dialog.Text='Detect running games / applications'
  $dialog.Size=New-Object Drawing.Size(760,440)
  $dialog.StartPosition='CenterParent'
  $dialog.BackColor=[Drawing.Color]::FromArgb(29,35,45)
  $dialog.ForeColor=[Drawing.Color]::Gainsboro
  $script:detectedGameList=New-Object Windows.Forms.ListBox
  $script:detectedGameList.Location='15,15'
  $script:detectedGameList.Size='710,290'
  $script:detectedGameList.Anchor='Top,Bottom,Left,Right'
  $dialog.Controls.Add($script:detectedGameList)
  $script:detectedGameStatus=New-Object Windows.Forms.Label
  $script:detectedGameStatus.Text='Detection has not been run.'
  $script:detectedGameStatus.Location='15,315'
  $script:detectedGameStatus.Size='710,35'
  $dialog.Controls.Add($script:detectedGameStatus)
  $refresh=New-Object Windows.Forms.Button
  $refresh.Text='Refresh list';$refresh.Location='15,355';$refresh.Size='150,35'
  $dialog.Controls.Add($refresh)
  $use=New-Object Windows.Forms.Button
  $use.Text='Use selected app';$use.Location='180,355';$use.Size='170,35'
  $dialog.Controls.Add($use)
  $close=New-Object Windows.Forms.Button
  $close.Text='Close';$close.Location='575,355';$close.Size='150,35'
  $dialog.Controls.Add($close)
  $refresh.Add_Click({RefreshDetectedGames})
  $use.Add_Click({if(UseDetectedGame){$script:detectedDialog.Close()}})
  $dialog.Add_Shown({RefreshDetectedGames})
  $close.Add_Click({$script:detectedDialog.Close()})
  [void]$dialog.ShowDialog($f)
}
function GetFramePacingSummary([string]$csvPath,[string]$processName,[string]$captureLabel='') {
  if(-not(Test-Path -LiteralPath $csvPath)){throw 'PresentMon did not create a CSV file. Check its console output and permissions.'}
  $rows=@(Import-Csv -LiteralPath $csvPath -ErrorAction Stop)
  if($rows.Count -eq 0){throw 'The capture contains no frame records. Confirm the game was rendering during the capture.'}
  $column=$null
  foreach($candidate in @('MsBetweenPresents','MsBetweenDisplayChange')){
    if($rows[0].PSObject.Properties.Name -contains $candidate){$column=$candidate;break}
  }
  if(-not $column){throw ('No supported frame-time column was found. CSV columns: '+($rows[0].PSObject.Properties.Name -join ', '))}
  $times=New-Object 'System.Collections.Generic.List[double]'
  foreach($row in $rows){
    $value=0.0
    if([double]::TryParse([string]$row.$column,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$value) -and $value -gt 0 -and $value -lt 1000){$times.Add($value)}
  }
  if($times.Count -lt 30){throw "Only $($times.Count) valid frame-time samples were found. Capture a longer gameplay segment."}
  $sorted=@($times|Sort-Object)
  $avg=[math]::Round((($times|Measure-Object -Average).Average),2)
  $p95Index=[math]::Min($sorted.Count-1,[math]::Max(0,[math]::Ceiling($sorted.Count*0.95)-1))
  $p99Index=[math]::Min($sorted.Count-1,[math]::Max(0,[math]::Ceiling($sorted.Count*0.99)-1))
  $p999Index=[math]::Min($sorted.Count-1,[math]::Max(0,[math]::Ceiling($sorted.Count*0.999)-1))
  $p95=[math]::Round($sorted[$p95Index],2);$p99=[math]::Round($sorted[$p99Index],2);$p999=[math]::Round($sorted[$p999Index],2)
  $fps=[math]::Round(1000/$avg,1);$low1=[math]::Round(1000/$p99,1);$low01=[math]::Round(1000/$p999,1)
  $summary=[pscustomobject]@{TimestampUtc=[DateTime]::UtcNow.ToString('o');ProcessName=$processName;CaptureLabel=$captureLabel;Frames=$times.Count;AverageFrameTimeMs=$avg;AverageFpsFromFrameTime=$fps;P95FrameTimeMs=$p95;P99FrameTimeMs=$p99;P99_9FrameTimeMs=$p999;Approx1PercentLowFps=$low1;Approx0_1PercentLowFps=$low01;FrameTimeColumn=$column;CsvPath=$csvPath}
  $history=Join-Path $env:LOCALAPPDATA 'UHD620Overdrive\frame-pacing-history.jsonl'
  $summary|ConvertTo-Json -Compress|Add-Content -LiteralPath $history -Encoding UTF8
  return $summary
}
function ShowFramePacingAnalyzer {
  $name=[IO.Path]::GetFileNameWithoutExtension($script:game.Text.Trim())
  if($name -notmatch '^[A-Za-z0-9_.-]+$'){[Windows.Forms.MessageBox]::Show('Load a game profile or enter a valid process name first.','Frame pacing analyzer')|Out-Null;return}
  $dialog=New-Object Windows.Forms.Form
  $dialog.Text='Frame pacing analyzer — '+$name;$dialog.Size=New-Object Drawing.Size(760,470);$dialog.StartPosition='CenterParent'
  $intro=New-Object Windows.Forms.Label;$intro.Text='PresentMon captures per-frame timing for 60 seconds. Keep the game running and play normally.';$intro.Location='15,12';$intro.Size='710,42';$dialog.Controls.Add($intro)
  $pathBox=New-Object Windows.Forms.TextBox;$pathBox.Location='15,75';$pathBox.Size='560,25';$pathBox.Anchor='Top,Left,Right';$dialog.Controls.Add($pathBox)
  $browse=New-Object Windows.Forms.Button;$browse.Text='Browse PresentMon...';$browse.Location='590,72';$browse.Size='135,30';$browse.Anchor='Top,Right';$dialog.Controls.Add($browse)
  $labelCaption=New-Object Windows.Forms.Label;$labelCaption.Text='Capture label (optional — e.g. 720p Low — frontline):';$labelCaption.Location='15,108';$labelCaption.Size='350,22';$dialog.Controls.Add($labelCaption)
  $labelBox=New-Object Windows.Forms.TextBox;$labelBox.Location='365,105';$labelBox.Size='360,25';$labelBox.Anchor='Top,Left,Right';$dialog.Controls.Add($labelBox)
  $output=New-Object Windows.Forms.TextBox;$output.Multiline=$true;$output.ReadOnly=$true;$output.ScrollBars='Vertical';$output.Font=New-Object Drawing.Font('Consolas',9);$output.Location='15,140';$output.Size='710,225';$output.Anchor='Top,Bottom,Left,Right';$dialog.Controls.Add($output)
  $status=New-Object Windows.Forms.Label;$status.Text='Select PresentMon.exe, then start a capture.';$status.Location='15,375';$status.Size='710,25';$status.Anchor='Bottom,Left,Right';$dialog.Controls.Add($status)
  $capture=New-Object Windows.Forms.Button;$capture.Text='Capture 60 seconds';$capture.Location='15,410';$capture.Size='180,32';$capture.Anchor='Bottom,Left';$dialog.Controls.Add($capture)
  $close=New-Object Windows.Forms.Button;$close.Text='Close';$close.Location='605,410';$close.Size='120,32';$close.Anchor='Bottom,Right';$dialog.Controls.Add($close)
  $script:frameCaptureTimer=$null;$script:frameCaptureProcess=$null
  $browse.Add_Click({
    $picker=New-Object Windows.Forms.OpenFileDialog;$picker.Title='Select PresentMon console executable';$picker.Filter='PresentMon executable (PresentMon.exe)|PresentMon.exe|Executable files (*.exe)|*.exe'
    if($picker.ShowDialog($dialog) -eq [Windows.Forms.DialogResult]::OK){$pathBox.Text=$picker.FileName};$picker.Dispose()
  })
  $capture.Add_Click({
    $exe=$pathBox.Text.Trim()
    if(-not(Test-Path -LiteralPath $exe -PathType Leaf) -or [IO.Path]::GetFileName($exe) -ine 'PresentMon.exe'){[Windows.Forms.MessageBox]::Show('Select the official PresentMon.exe file.','Frame pacing analyzer')|Out-Null;return}
    if(@(Get-Process -Name $name -ErrorAction SilentlyContinue).Count -eq 0){[Windows.Forms.MessageBox]::Show('The selected game is not running. Start it first.','Frame pacing analyzer')|Out-Null;return}
    $folder=Join-Path $env:LOCALAPPDATA 'UHD620Overdrive\FramePacing';New-Item -ItemType Directory -Path $folder -Force|Out-Null
    $script:frameCaptureLabel=$labelBox.Text.Trim()
    $csv=Join-Path $folder ($name+'-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'.csv')
    $argsText='-process_name "'+$name+'.exe" -output_file "'+$csv+'" -timed 60 -terminate_after_timed -no_console_stats'
    try{
      $info=New-Object Diagnostics.ProcessStartInfo;$info.FileName=$exe;$info.Arguments=$argsText;$info.WorkingDirectory=(Split-Path -Parent $exe);$info.UseShellExecute=$true
      $script:frameCaptureProcess=[Diagnostics.Process]::Start($info);if(-not $script:frameCaptureProcess){throw 'PresentMon did not start.'}
      $capture.Enabled=$false;$status.Text='Capturing for 60 seconds. Return to the game and play normally.';$output.Text='Capture started: '+(Get-Date).ToString('s')
      $script:frameCaptureTimer=New-Object Windows.Forms.Timer;$script:frameCaptureTimer.Interval=1000
      $script:frameCaptureTimer.Add_Tick({
        try{
          if($script:frameCaptureProcess.HasExited){
            $script:frameCaptureTimer.Stop();$script:frameCaptureTimer.Dispose();$script:frameCaptureTimer=$null;$capture.Enabled=$true
            $summary=GetFramePacingSummary $csv $name $script:frameCaptureLabel
            $output.Text=('Label: {0}{9}Frames: {1}{9}Average frame time: {2} ms{9}Average FPS (derived): {3}{9}P95 frame time: {4} ms{9}P99 frame time: {5} ms{9}Approx. 1% low: {6} FPS{9}Approx. 0.1% low: {7} FPS{9}CSV: {8}{9}{9}Higher percentile frame times indicate longer frames and potential stutter.' -f $(if($summary.CaptureLabel){$summary.CaptureLabel}else{'(unlabelled)'}),$summary.Frames,$summary.AverageFrameTimeMs,$summary.AverageFpsFromFrameTime,$summary.P95FrameTimeMs,$summary.P99FrameTimeMs,$summary.Approx1PercentLowFps,$summary.Approx0_1PercentLowFps,$csv,[Environment]::NewLine)
            $status.Text='Capture complete. Summary saved to local history.';Log ('Frame pacing capture completed for '+$name+' ('+$summary.Frames+' frames).')
          }
        }catch{$script:frameCaptureTimer.Stop();$script:frameCaptureTimer.Dispose();$script:frameCaptureTimer=$null;$capture.Enabled=$true;$status.Text='Capture analysis failed.';$output.AppendText([Environment]::NewLine+$_.Exception.Message);Log ('Frame pacing analysis failed: '+$_.Exception.Message)}
      })
      $script:frameCaptureTimer.Start()
    }catch{$capture.Enabled=$true;$status.Text='Could not start PresentMon.';$output.AppendText([Environment]::NewLine+$_.Exception.Message);Log ('PresentMon launch failed: '+$_.Exception.Message)}
  })
  $close.Add_Click({if($script:frameCaptureTimer){$script:frameCaptureTimer.Stop();$script:frameCaptureTimer.Dispose();$script:frameCaptureTimer=$null};$dialog.Close()})
  [void]$dialog.ShowDialog($f)
}
function GetFramePacingHistory {
  $path=Join-Path $env:LOCALAPPDATA 'UHD620Overdrive\frame-pacing-history.jsonl'
  $records=New-Object 'System.Collections.Generic.List[object]'
  if(-not(Test-Path -LiteralPath $path)){return @()}
  foreach($line in @(Get-Content -LiteralPath $path -ErrorAction SilentlyContinue)){
    if([string]::IsNullOrWhiteSpace($line)){continue}
    try{
      $item=$line|ConvertFrom-Json -ErrorAction Stop
      if($item.ProcessName -and $item.CsvPath -and $item.Frames -gt 0 -and $item.AverageFpsFromFrameTime -gt 0){
        $records.Add($item)
      }
    }catch{continue}
  }
  return @($records|Sort-Object TimestampUtc -Descending)
}
function ShowFramePacingComparison {
  $records=@(GetFramePacingHistory)
  if($records.Count -eq 0){
    [Windows.Forms.MessageBox]::Show('No valid frame-pacing captures were found yet. Run the Frame pacing analyzer first.','Frame pacing comparisons')|Out-Null
    return
  }
  $dialog=New-Object Windows.Forms.Form
  $dialog.Text='Frame pacing history and comparison';$dialog.Size=New-Object Drawing.Size(900,610);$dialog.StartPosition='CenterParent'
  $intro=New-Object Windows.Forms.Label
  $intro.Text='Select exactly two captures to compare. Use the same game scene, duration, power plan and in-game settings for meaningful results.'
  $intro.Location='15,12';$intro.Size='850,38';$dialog.Controls.Add($intro)
  $list=New-Object Windows.Forms.ListBox
  $list.SelectionMode='MultiExtended';$list.HorizontalScrollbar=$true
  $list.Location='15,58';$list.Size='850,210';$list.Anchor='Top,Left,Right';$dialog.Controls.Add($list)
  $script:framePacingHistoryItems=$records
  foreach($record in $records){
    $stamp=$record.TimestampUtc
    try{$stamp=([DateTime]::Parse($record.TimestampUtc).ToLocalTime()).ToString('yyyy-MM-dd HH:mm:ss')}catch{}
    $captureName=if($record.CaptureLabel){$record.CaptureLabel}else{'(unlabelled)'}
    $label='{0} | {1} | {2} | {3} FPS | P99 {4} ms | 1% low {5} | {6} frames' -f $stamp,$record.ProcessName,$captureName,$record.AverageFpsFromFrameTime,$record.P99FrameTimeMs,$record.Approx1PercentLowFps,$record.Frames
    [void]$list.Items.Add($label)
  }
  $detail=New-Object Windows.Forms.TextBox
  $detail.Multiline=$true;$detail.ReadOnly=$true;$detail.ScrollBars='Vertical';$detail.Font=New-Object Drawing.Font('Consolas',9)
  $detail.Location='15,280';$detail.Size='850,230';$detail.Anchor='Top,Bottom,Left,Right';$dialog.Controls.Add($detail)
  $compare=New-Object Windows.Forms.Button;$compare.Text='Compare selected (2)';$compare.Location='15,525';$compare.Size='175,32';$compare.Anchor='Bottom,Left';$dialog.Controls.Add($compare)
  $openCsv=New-Object Windows.Forms.Button;$openCsv.Text='Open selected CSV';$openCsv.Location='205,525';$openCsv.Size='155,32';$openCsv.Anchor='Bottom,Left';$dialog.Controls.Add($openCsv)
  $refresh=New-Object Windows.Forms.Button;$refresh.Text='Refresh history';$refresh.Location='375,525';$refresh.Size='145,32';$refresh.Anchor='Bottom,Left';$dialog.Controls.Add($refresh)
  $close=New-Object Windows.Forms.Button;$close.Text='Close';$close.Location='745,525';$close.Size='120,32';$close.Anchor='Bottom,Right';$dialog.Controls.Add($close)
  $list.Add_SelectedIndexChanged({
    if($list.SelectedIndices.Count -eq 1){
      $r=$script:framePacingHistoryItems[$list.SelectedIndices[0]]
      $detail.Text=($r|ConvertTo-Json -Depth 5)
    }
  })
  $compare.Add_Click({
    if($list.SelectedIndices.Count -ne 2){
      [Windows.Forms.MessageBox]::Show('Select exactly two capture records.','Frame pacing comparisons')|Out-Null
      return
    }
    $a=$script:framePacingHistoryItems[$list.SelectedIndices[0]]
    $b=$script:framePacingHistoryItems[$list.SelectedIndices[1]]
    $fpsDelta=[math]::Round([double]$a.AverageFpsFromFrameTime-[double]$b.AverageFpsFromFrameTime,1)
    $p99Delta=[math]::Round([double]$a.P99FrameTimeMs-[double]$b.P99FrameTimeMs,2)
    $lowDelta=[math]::Round([double]$a.Approx1PercentLowFps-[double]$b.Approx1PercentLowFps,1)
    $detail.Text=@(
      'CAPTURE A (newer/first selected)'
      ('Game: {0} | Label: {1} | Frames: {2} | Average FPS: {3} | P99: {4} ms | Approx. 1% low: {5} FPS' -f $a.ProcessName,$(if($a.CaptureLabel){$a.CaptureLabel}else{'(unlabelled)'}),$a.Frames,$a.AverageFpsFromFrameTime,$a.P99FrameTimeMs,$a.Approx1PercentLowFps)
      ('Timestamp: '+$a.TimestampUtc)
      ('CSV: '+$a.CsvPath)
      ''
      'CAPTURE B (second selected)'
      ('Game: {0} | Label: {1} | Frames: {2} | Average FPS: {3} | P99: {4} ms | Approx. 1% low: {5} FPS' -f $b.ProcessName,$(if($b.CaptureLabel){$b.CaptureLabel}else{'(unlabelled)'}),$b.Frames,$b.AverageFpsFromFrameTime,$b.P99FrameTimeMs,$b.Approx1PercentLowFps)
      ('Timestamp: '+$b.TimestampUtc)
      ('CSV: '+$b.CsvPath)
      ''
      'A minus B'
      ('Average FPS: {0} FPS' -f $fpsDelta)
      ('P99 frame time: {0} ms (negative means shorter frames in A)' -f $p99Delta)
      ('Approx. 1% low: {0} FPS' -f $lowDelta)
      ''
      'Interpretation: this is a descriptive comparison, not proof that a resolution or graphics setting caused the difference. Keep scene, duration, game state, power plan, background load and PresentMon version as consistent as possible.'
    ) -join [Environment]::NewLine
  })
  $openCsv.Add_Click({
    if($list.SelectedIndices.Count -ne 1){[Windows.Forms.MessageBox]::Show('Select one capture first.','Open capture CSV')|Out-Null;return}
    $r=$script:framePacingHistoryItems[$list.SelectedIndices[0]]
    if(Test-Path -LiteralPath $r.CsvPath -PathType Leaf){Start-Process -FilePath $r.CsvPath}
    else{[Windows.Forms.MessageBox]::Show('The original CSV is no longer at the saved path.','Open capture CSV')|Out-Null}
  })
  $refresh.Add_Click({
    $updated=@(GetFramePacingHistory)
    $script:framePacingHistoryItems=$updated;$list.Items.Clear()
    foreach($record in $updated){
      $stamp=$record.TimestampUtc
      try{$stamp=([DateTime]::Parse($record.TimestampUtc).ToLocalTime()).ToString('yyyy-MM-dd HH:mm:ss')}catch{}
      $captureName=if($record.CaptureLabel){$record.CaptureLabel}else{'(unlabelled)'}
      [void]$list.Items.Add(('{0} | {1} | {2} | {3} FPS | P99 {4} ms | 1% low {5} | {6} frames' -f $stamp,$record.ProcessName,$captureName,$record.AverageFpsFromFrameTime,$record.P99FrameTimeMs,$record.Approx1PercentLowFps,$record.Frames))
    }
    $detail.Clear()
  })
  $close.Add_Click({$dialog.Close()})
  [void]$dialog.ShowDialog($f)
}
function ShowGamePerformanceMonitor {
  $name=[IO.Path]::GetFileNameWithoutExtension($script:game.Text.Trim())
  if($name -notmatch '^[A-Za-z0-9_.-]+$'){[Windows.Forms.MessageBox]::Show('Enter a game process name first.','Performance monitor')|Out-Null;return}
  $dialog=New-Object Windows.Forms.Form;$script:performanceDialog=$dialog
  $dialog.Text=('Game performance monitor — '+$name);$dialog.Size=New-Object Drawing.Size(700,390);$dialog.StartPosition='CenterParent'
  $dialog.BackColor=[Drawing.Color]::FromArgb(29,35,45);$dialog.ForeColor=[Drawing.Color]::Gainsboro
  $status=New-Object Windows.Forms.Label;$status.Text='Samples every 2.5 seconds. Start monitoring when the game is running.';$status.Location='15,15';$status.Size='650,40';$dialog.Controls.Add($status)
  $output=New-Object Windows.Forms.TextBox;$output.Multiline=$true;$output.ReadOnly=$true;$output.ScrollBars='Vertical';$output.Font=New-Object Drawing.Font('Consolas',9);$output.Location='15,60';$output.Size='650,225';$output.Anchor='Top,Bottom,Left,Right';$dialog.Controls.Add($output)
  $start=New-Object Windows.Forms.Button;$start.Text='Start monitoring';$start.Location='15,300';$start.Size='145,35';$dialog.Controls.Add($start)
  $stop=New-Object Windows.Forms.Button;$stop.Text='Stop and save';$stop.Location='175,300';$stop.Size='145,35';$stop.Enabled=$false;$dialog.Controls.Add($stop)
  $close=New-Object Windows.Forms.Button;$close.Text='Close';$close.Location='530,300';$close.Size='135,35';$dialog.Controls.Add($close)
  $script:performanceName=$name;$script:performanceOutput=$output;$script:performanceStatus=$status;$script:performanceStart=$start;$script:performanceStop=$stop;$script:performanceState=$null
  $script:performanceTimer=New-Object Windows.Forms.Timer;$script:performanceTimer.Interval=2500
  $script:performanceTimer.Add_Tick({
    $st=$script:performanceState;if(-not $st){return};$now=[DateTime]::UtcNow;$elapsed=($now-$st.LastUtc).TotalSeconds;if($elapsed -le 0){return}
    $cpu=0.0;$ram=0L;$count=0
    foreach($p in @(Get-Process -Name $st.Name -ErrorAction SilentlyContinue)){try{$k=[string]$p.Id;$v=$p.TotalProcessorTime.TotalSeconds;if($st.Prev.ContainsKey($k)){$d=$v-[double]$st.Prev[$k];if($d -ge 0){$cpu+=$d}};$st.Prev[$k]=$v;$ram+=[long]$p.WorkingSet64;$count++}catch{}}
    $cores=[Math]::Max(1,[int]$env:NUMBER_OF_PROCESSORS);$pct=[Math]::Round(($cpu/$elapsed/$cores)*100,1);$mb=[Math]::Round($ram/1MB,1)
    $sample=[pscustomobject]@{TimestampUtc=$now.ToString('o');ProcessName=$st.Name;ProcessCount=$count;CpuPercent=$pct;WorkingSetMB=$mb};$st.Samples.Add($sample)
    try{$sample|ConvertTo-Json -Compress|Add-Content -LiteralPath $st.Path -Encoding UTF8}catch{Log ('Game monitor save failed: '+$_.Exception.Message)}
    $st.LastUtc=$now;$script:performanceOutput.AppendText(('{0} CPU {1}% RAM {2} MB processes {3}' -f $now.ToLocalTime().ToString('HH:mm:ss'),$pct,$mb,$count)+[Environment]::NewLine)
    $script:performanceStatus.Text=('Monitoring '+$st.Name+' — '+$st.Samples.Count+' samples; CPU normalized across '+$cores+' logical processors.')
    if($count -eq 0){$script:performanceTimer.Stop();$script:performanceStart.Enabled=$false;$script:performanceStop.Enabled=$true;$script:performanceStatus.Text='Game process exited. Press Stop and save to view the session summary.'}
  })
  $start.Add_Click({
    $initial=@(Get-Process -Name $script:performanceName -ErrorAction SilentlyContinue)
    if($initial.Count -eq 0){[Windows.Forms.MessageBox]::Show('The selected game is not running. Start it first, then try again.','Performance monitor')|Out-Null;return}
    $path=Join-Path $env:LOCALAPPDATA 'UHD620Overdrive\game-performance.jsonl';$dir=Split-Path -Parent $path;if(-not(Test-Path -LiteralPath $dir)){New-Item -ItemType Directory -Path $dir -Force|Out-Null}
    $previous=@{};foreach($p in $initial){try{$previous[[string]$p.Id]=$p.TotalProcessorTime.TotalSeconds}catch{}}
    $script:performanceState=[pscustomobject]@{Name=$script:performanceName;Path=$path;Prev=$previous;LastUtc=[DateTime]::UtcNow;Samples=(New-Object 'System.Collections.Generic.List[object]')}
    $script:performanceTimer.Start();$script:performanceStart.Enabled=$false;$script:performanceStop.Enabled=$true;$script:performanceStatus.Text=('Recording to '+$path);$script:performanceOutput.AppendText(('Started '+(Get-Date).ToString('s'))+[Environment]::NewLine);Log ('Started game monitor for '+$script:performanceName)
  })
  $stop.Add_Click({
    $script:performanceTimer.Stop();$st=$script:performanceState
    if($st -and $st.Samples.Count -gt 0){$cp=@($st.Samples|ForEach-Object{$_.CpuPercent});$mm=@($st.Samples|ForEach-Object{$_.WorkingSetMB});$summary=('Session: {0} samples; CPU avg/peak {1}%/{2}%; RAM avg/peak {3}/{4} MB.' -f $st.Samples.Count,[Math]::Round(($cp|Measure-Object -Average).Average,1),[Math]::Round(($cp|Measure-Object -Maximum).Maximum,1),[Math]::Round(($mm|Measure-Object -Average).Average,1),[Math]::Round(($mm|Measure-Object -Maximum).Maximum,1));$script:performanceOutput.AppendText($summary+[Environment]::NewLine);Log $summary}else{$script:performanceOutput.AppendText('No samples captured.'+[Environment]::NewLine)}
    $script:performanceStart.Enabled=$true;$script:performanceStop.Enabled=$false;$script:performanceStatus.Text='Monitoring stopped. Captured samples remain in the local JSONL log.'
  })
  $close.Add_Click({$script:performanceTimer.Stop();$script:performanceState=$null;$script:performanceDialog.Close()})
  $dialog.Add_FormClosing({if($script:performanceTimer){$script:performanceTimer.Stop();$script:performanceTimer.Dispose()};$script:performanceState=$null})
  [void]$dialog.ShowDialog($f)
}
function GetGamePerformanceSessions {
  $path=Join-Path $env:LOCALAPPDATA 'UHD620Overdrive\game-performance.jsonl'
  $sessions=New-Object 'System.Collections.Generic.List[object]'
  if(-not(Test-Path -LiteralPath $path)){return @()}
  $current=$null
  foreach($line in (Get-Content -LiteralPath $path -ErrorAction SilentlyContinue)){
    if([string]::IsNullOrWhiteSpace($line)){continue}
    try{$sample=$line|ConvertFrom-Json -ErrorAction Stop}catch{continue}
    if(-not $sample.TimestampUtc -or -not $sample.ProcessName){continue}
    try{$stamp=[DateTime]::Parse([string]$sample.TimestampUtc,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::RoundtripKind)}catch{continue}
    $newSession=$false
    if(-not $current){$newSession=$true}
    elseif([string]$sample.ProcessName -ne $current.ProcessName){$newSession=$true}
    elseif(($stamp-$current.LastSample).TotalSeconds -gt 15){$newSession=$true}
    if($newSession){
      $current=[pscustomobject]@{ProcessName=[string]$sample.ProcessName;Start=$stamp;End=$stamp;LastSample=$stamp;Samples=(New-Object 'System.Collections.Generic.List[object]')}
      $sessions.Add($current)
    }
    $cpuValue=0.0;$ramValue=0.0
    try{$cpuValue=[double]$sample.CpuPercent}catch{}
    try{$ramValue=[double]$sample.WorkingSetMB}catch{}
    $current.Samples.Add([pscustomobject]@{CpuPercent=$cpuValue;WorkingSetMB=$ramValue;Timestamp=$stamp})
    $current.End=$stamp;$current.LastSample=$stamp
  }
  return @($sessions.ToArray())
}
function ShowGamePerformanceHistory {
  $dialog=New-Object Windows.Forms.Form
  $dialog.Text='Game performance history'
  $dialog.Size=New-Object Drawing.Size(850,570)
  $dialog.StartPosition='CenterParent'
  $dialog.BackColor=[Drawing.Color]::FromArgb(29,35,45)
  $dialog.ForeColor=[Drawing.Color]::Gainsboro
  $hint=New-Object Windows.Forms.Label
  $hint.Text='Sessions are inferred from sample timestamps and process names. Select one session for details or two to compare.'
  $hint.Location='15,12';$hint.Size='800,35';$dialog.Controls.Add($hint)
  $list=New-Object Windows.Forms.ListBox
  $list.Location='15,55';$list.Size='805,220';$list.SelectionMode='MultiExtended'
  $list.Anchor='Top,Left,Right';$dialog.Controls.Add($list)
  $details=New-Object Windows.Forms.TextBox
  $details.Location='15,290';$details.Size='805,190';$details.Multiline=$true
  $details.ReadOnly=$true;$details.ScrollBars='Vertical'
  $details.Font=New-Object Drawing.Font('Consolas',9)
  $details.Anchor='Top,Bottom,Left,Right';$dialog.Controls.Add($details)
  $refresh=New-Object Windows.Forms.Button
  $refresh.Text='Refresh history';$refresh.Location='15,490';$refresh.Size='145,35';$dialog.Controls.Add($refresh)
  $compare=New-Object Windows.Forms.Button
  $compare.Text='Compare selected';$compare.Location='175,490';$compare.Size='155,35';$dialog.Controls.Add($compare)
  $close=New-Object Windows.Forms.Button
  $close.Text='Close';$close.Location='685,490';$close.Size='135,35';$dialog.Controls.Add($close)
  $script:historyList=$list;$script:historyDetails=$details;$script:historySessions=@()
  $refresh.Add_Click({
    $script:historySessions=@(GetGamePerformanceSessions)
    $script:historyList.Items.Clear()
    foreach($session in $script:historySessions){
      $cpu=@($session.Samples|ForEach-Object{[double]$_.CpuPercent})
      $ram=@($session.Samples|ForEach-Object{[double]$_.WorkingSetMB})
      $avgCpu=[Math]::Round(($cpu|Measure-Object -Average).Average,1)
      $peakCpu=[Math]::Round(($cpu|Measure-Object -Maximum).Maximum,1)
      $avgRam=[Math]::Round(($ram|Measure-Object -Average).Average,1)
      $peakRam=[Math]::Round(($ram|Measure-Object -Maximum).Maximum,1)
      $session|Add-Member -NotePropertyName AverageCpu -NotePropertyValue $avgCpu -Force
      $session|Add-Member -NotePropertyName PeakCpu -NotePropertyValue $peakCpu -Force
      $session|Add-Member -NotePropertyName AverageRam -NotePropertyValue $avgRam -Force
      $session|Add-Member -NotePropertyName PeakRam -NotePropertyValue $peakRam -Force
      $label=('{0} | {1} | {2} samples | CPU avg/peak {3}/{4}% | RAM avg/peak {5}/{6} MB' -f $session.ProcessName,$session.Start.ToLocalTime().ToString('yyyy-MM-dd HH:mm'),$session.Samples.Count,$avgCpu,$peakCpu,$avgRam,$peakRam)
      [void]$script:historyList.Items.Add($label)
    }
    if($script:historySessions.Count -eq 0){$script:historyDetails.Text='No recorded game sessions found. Start the Performance Monitor while a game is running.'}
    else{$script:historyDetails.Text=('Loaded {0} inferred sessions from the local performance log.' -f $script:historySessions.Count)}
  })
  $list.Add_SelectedIndexChanged({
    $indices=@($script:historyList.SelectedIndices)
    if($indices.Count -eq 1){
      $session=$script:historySessions[[int]$indices[0]]
      $nl=[Environment]::NewLine
      $script:historyDetails.Text=('Game: {0}{8}Start: {1}{8}End: {2}{8}Samples: {3}{8}Average CPU: {4}%{8}Peak CPU: {5}%{8}Average working set: {6} MB{8}Peak working set: {7} MB{8}{8}CPU is process CPU time normalized to total logical CPU capacity. RAM is aggregate working set.' -f $session.ProcessName,$session.Start.ToLocalTime(),$session.End.ToLocalTime(),$session.Samples.Count,$session.AverageCpu,$session.PeakCpu,$session.AverageRam,$session.PeakRam,$nl)
    }
  })
  $compare.Add_Click({
    $indices=@($script:historyList.SelectedIndices)
    if($indices.Count -ne 2){[Windows.Forms.MessageBox]::Show('Select exactly two sessions to compare.','Performance history')|Out-Null;return}
    $one=$script:historySessions[[int]$indices[0]];$two=$script:historySessions[[int]$indices[1]]
    $cpuDelta=[Math]::Round(($two.AverageCpu-$one.AverageCpu),1)
    $ramDelta=[Math]::Round(($two.AverageRam-$one.AverageRam),1)
    $cpuWord=if($cpuDelta -lt 0){'lower'}elseif($cpuDelta -gt 0){'higher'}else{'unchanged'}
    $ramWord=if($ramDelta -lt 0){'lower'}elseif($ramDelta -gt 0){'higher'}else{'unchanged'}
    $nl=[Environment]::NewLine
    $script:historyDetails.Text=('Session A: {0} — {1}{8}Session B: {2} — {3}{8}{8}Average CPU: {4}% vs {5}% ({6} {7} percentage points){8}Average working set: {9} MB vs {10} MB ({11} {12} MB){8}{8}This compares recorded process CPU and RAM only. It does not establish FPS, GPU load, temperatures, or causation.' -f $one.ProcessName,$one.Start.ToLocalTime(),$two.ProcessName,$two.Start.ToLocalTime(),$one.AverageCpu,$two.AverageCpu,$cpuDelta,$cpuWord,$nl,$one.AverageRam,$two.AverageRam,[Math]::Abs($ramDelta),$ramWord)
  })
  $close.Add_Click({$dialog.Close()})
  $refresh.PerformClick()
  [void]$dialog.ShowDialog($f)
}
function GetLiveSystemSnapshot {
  $stamp=(Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
  $cpuLoad=$null
  try{
    $processors=@(Get-CimInstance Win32_Processor -ErrorAction Stop)
    if($processors.Count -gt 0){
      $loads=@($processors|Where-Object {$null -ne $_.LoadPercentage}|ForEach-Object {[double]$_.LoadPercentage})
      if($loads.Count -gt 0){$cpuLoad=[math]::Round(($loads|Measure-Object -Average).Average,1)}
    }
  }catch{Log "Live CPU sample unavailable: $($_.Exception.Message)"}
  $memory=$null
  try{
    $os=Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    $total=[math]::Round($os.TotalVisibleMemorySize/1MB,2)
    $available=[math]::Round($os.FreePhysicalMemory/1MB,2)
    $memory=[pscustomobject]@{TotalGB=$total;AvailableGB=$available;UsedGB=[math]::Round($total-$available,2);UsedPercent=if($total -gt 0){[math]::Round(100*($total-$available)/$total,1)}else{$null}}
  }catch{Log "Live memory sample unavailable: $($_.Exception.Message)"}
  $battery=@()
  try{$battery=@(Get-CimInstance Win32_Battery -ErrorAction Stop|ForEach-Object {[pscustomobject]@{Name=$_.Name;ChargePercent=$_.EstimatedChargeRemaining;Status=[string]$_.Status;EstimatedRuntimeMinutes=$_.EstimatedRunTime}})}catch{Log "Live battery sample unavailable: $($_.Exception.Message)"}
  $volumes=@()
  try{$volumes=@(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction Stop|ForEach-Object {[pscustomobject]@{Drive=$_.DeviceID;FreeGB=if($_.FreeSpace){[math]::Round($_.FreeSpace/1GB,1)}else{0};SizeGB=if($_.Size){[math]::Round($_.Size/1GB,1)}else{$null}}})}catch{Log "Live disk sample unavailable: $($_.Exception.Message)"}
  $power='Unavailable'
  try{$power=(powercfg /getactivescheme 2>$null)-join ' '}catch{}
  [pscustomobject]@{SampledAt=$stamp;CpuLoadPercent=$cpuLoad;Memory=$memory;Battery=$battery;FixedVolumes=$volumes;ActivePowerPlan=$power;GpuUtilization='Not queried: no reliable GPU utilization provider is configured.';Temperature='Not available from this Windows inventory.'}
}
function UpdateLiveSystemMonitor {
  if(-not $script:liveMonitorOutput){return}
  try{
    $snapshot=GetLiveSystemSnapshot
    $script:liveMonitorOutput.Text=$snapshot|ConvertTo-Json -Depth 5
  }catch{$script:liveMonitorOutput.Text="Live monitor sample failed: $($_.Exception.Message)"}
}
function ShowGameOptimizationAdvisor {
  $dialog=New-Object Windows.Forms.Form
  $dialog.Text='Game optimization advisor'
  $dialog.Size=New-Object Drawing.Size(780,540)
  $dialog.StartPosition='CenterParent'
  $dialog.BackColor=[Drawing.Color]::FromArgb(29,35,45)
  $dialog.ForeColor=[Drawing.Color]::Gainsboro
  $intro=New-Object Windows.Forms.Label
  $intro.Text='Evidence-based suggestions from your recorded sessions and Intel UHD 620 profile. Nothing is changed automatically.'
  $intro.Location='15,12';$intro.Size='735,40';$dialog.Controls.Add($intro)
  $report=New-Object Windows.Forms.TextBox
  $report.Location='15,60';$report.Size='735,385';$report.Multiline=$true
  $report.ReadOnly=$true;$report.ScrollBars='Vertical'
  $report.Font=New-Object Drawing.Font('Consolas',9)
  $report.Anchor='Top,Bottom,Left,Right';$dialog.Controls.Add($report)
  $close=New-Object Windows.Forms.Button
  $close.Text='Close';$close.Location='615,455';$close.Size='135,35';$dialog.Controls.Add($close)
  $sessions=@(GetGamePerformanceSessions)
  if($sessions.Count -eq 0){
    $nl=[Environment]::NewLine
    $report.Text=('No performance sessions are recorded yet.'+$nl+$nl+'Start a game, open Gaming > Performance Monitor, and record a session first.'+$nl+$nl+'UHD 620 starting point:'+$nl+'- Try 1280x720 and Low preset for demanding games.'+$nl+'- Lower shadows, ambient occlusion, reflections, and antialiasing first.'+$nl+'- Try a 30 FPS cap if frame pacing is uneven.'+$nl+'- Keep textures at Low or Medium depending on stability.')
  }else{
    $latest=$sessions[$sessions.Count-1]
    $cpu=@($latest.Samples|ForEach-Object{[double]$_.CpuPercent})
    $ram=@($latest.Samples|ForEach-Object{[double]$_.WorkingSetMB})
    $avgCpu=[Math]::Round(($cpu|Measure-Object -Average).Average,1)
    $peakCpu=[Math]::Round(($cpu|Measure-Object -Maximum).Maximum,1)
    $avgRam=[Math]::Round(($ram|Measure-Object -Average).Average,1)
    $peakRam=[Math]::Round(($ram|Measure-Object -Maximum).Maximum,1)
    $previous=$null
    for($n=$sessions.Count-2;$n -ge 0;$n--){if($sessions[$n].ProcessName -eq $latest.ProcessName){$previous=$sessions[$n];break}}
    $lines=New-Object 'System.Collections.Generic.List[string]'
    $lines.Add(('GAME: {0}' -f $latest.ProcessName))
    $lines.Add(('LATEST SESSION: {0} | {1} samples' -f $latest.Start.ToLocalTime().ToString('yyyy-MM-dd HH:mm'),$latest.Samples.Count))
    $lines.Add(('CPU average / peak: {0}% / {1}%' -f $avgCpu,$peakCpu))
    $lines.Add(('Working-set RAM average / peak: {0} / {1} MB' -f $avgRam,$peakRam))
    $lines.Add('')
    $lines.Add('RECOMMENDED STARTING SETTINGS FOR INTEL UHD 620')
    $lines.Add('- Resolution: start at 1280x720 for demanding 3D games.')
    $lines.Add('- Preset: Low; raise individual settings only after a stable test.')
    $lines.Add('- Lower shadows, ambient occlusion, reflections, and antialiasing first.')
    $lines.Add('- Try a 30 FPS cap when frame pacing is uneven; use 60 only if stable.')
    $lines.Add('- Textures: Low or Medium depending on visual glitches and memory pressure.')
    $lines.Add('')
    $lines.Add('SESSION-BASED OBSERVATIONS')
    if($latest.Samples.Count -lt 5){$lines.Add('- This session has fewer than five samples; collect a longer run before comparing.')}
    if($previous){
      $oldCpu=@($previous.Samples|ForEach-Object{[double]$_.CpuPercent})
      $oldRam=@($previous.Samples|ForEach-Object{[double]$_.WorkingSetMB})
      $oldAvgCpu=[Math]::Round(($oldCpu|Measure-Object -Average).Average,1)
      $oldAvgRam=[Math]::Round(($oldRam|Measure-Object -Average).Average,1)
      $cpuDiff=[Math]::Round($avgCpu-$oldAvgCpu,1)
      $ramDiff=[Math]::Round($avgRam-$oldAvgRam,1)
      $lines.Add(('Compared with previous recorded {0} session:' -f $latest.ProcessName))
      $lines.Add(('  Average process CPU: {0}% vs {1}% ({2:+0.0;-0.0;0.0} percentage points)' -f $avgCpu,$oldAvgCpu,$cpuDiff))
      $lines.Add(('  Average working set: {0} MB vs {1} MB ({2:+0.0;-0.0;0.0} MB)' -f $avgRam,$oldAvgRam,$ramDiff))
      if($cpuDiff -ge 5){$lines.Add('- Process CPU rose noticeably. If gameplay felt worse too, test an in-game FPS cap and reduce CPU-heavy view distance, crowd, or simulation settings where available.')}
      elseif($cpuDiff -le -5){$lines.Add('- Process CPU was lower. Keep the same scene and frame cap in future tests to make comparisons more meaningful.')}
      else{$lines.Add('- Process CPU was broadly similar to the previous session.')}
      if($ramDiff -ge 150){$lines.Add('- Process working-set RAM increased. If the game stutters or system memory is tight, try one-step-lower textures and close unused browser tabs.')}
      elseif($ramDiff -le -150){$lines.Add('- Process working-set RAM was lower than the previous session.')}
      else{$lines.Add('- Process working-set RAM was broadly similar to the previous session.')}
    }else{$lines.Add('- No earlier session for this game was found. Record another session under similar gameplay conditions to compare.')}
    $lines.Add('')
    $lines.Add('IMPORTANT LIMITS')
    $lines.Add('- Process CPU percentage is normalized across logical processors; it is not total system CPU usage.')
    $lines.Add('- Working set is memory currently resident for this process group, not total system memory pressure.')
    $lines.Add('- GPU utilization, temperatures, FPS, frame times, and the exact game scene are not measured.')
    $lines.Add('- These observations do not prove a bottleneck or that a setting caused a change.')
    $report.Text=$lines -join [Environment]::NewLine
  }
  $close.Add_Click({$dialog.Close()})
  [void]$dialog.ShowDialog($f)
}
function ShowGameGraphicsGuide {
  $name=[IO.Path]::GetFileNameWithoutExtension($script:game.Text.Trim())
  if($name -notmatch '^[A-Za-z0-9_.-]+$'){
    [Windows.Forms.MessageBox]::Show('Enter a valid game process name or load a saved profile first.','Graphics guide')|Out-Null
    return
  }
  $resolution=[string]$script:gameResolution.SelectedItem
  $preset=[string]$script:gameGraphicsPreset.SelectedItem
  if($resolution -notin @('1280x720','1366x768','1600x900','Native / game default')){$resolution='1280x720'}
  if($preset -notin @('Low','Balanced')){$preset='Low'}
  if($name -match '(?i)^foxhole$'){
    $lines=@(
      'GAME: FOXHOLE — INTEL UHD 620 STARTER PROFILE'
      'Hardware target: Core i5-8365U, Intel UHD Graphics 620, 16 GB RAM'
      'Starting resolution: 1280x720'
      'Graphics preset: Low'
      'Process priority: Normal (no priority boost applied by default)'
      ''
      'IN-GAME TUNING'
      '- Start with the lowest available overall graphics preset.'
      '- Reduce or disable shadows and other expensive visual effects first.'
      '- Keep anti-aliasing and post-processing at Off or Low where those options exist.'
      '- Start with a 30 FPS in-game cap if the game offers one; remove the cap only to test whether frame pacing remains stable.'
      '- Keep textures Low initially; test Medium only if system memory remains available and stutter does not increase.'
      '- Use 1280x720 first. Try a higher resolution only after the busy-scene test is stable.'
      ''
      'REPEATABLE TEST PLAN'
      '1. Plug the laptop into AC power and use the same Windows power plan for every comparison.'
      '2. Record a 3–5 minute quiet-area session.'
      '3. Record a similar-length ordinary frontline session.'
      '4. Record a similar-length busy battle session.'
      '5. Compare frame-pacing captures plus perceived smoothness; keep scenes and conditions as consistent as possible.'
      ''
      'IMPORTANT LIMITS'
      '- UHD 620 is below Foxhole published minimum GPU requirements; no target FPS can be promised.'
      '- Frame pacing captures do not measure GPU utilization or temperatures.'
      '- Process CPU/RAM history alone cannot prove a graphics bottleneck or a specific FPS improvement.'
      '- Detection may show a different executable name on your Steam installation. Use Detect running apps while Foxhole is open and select the actual game process if needed.'
      '- This profile does not edit Foxhole configuration files or force graphics settings.'
    )
    [Windows.Forms.MessageBox]::Show(($lines -join [Environment]::NewLine),'Foxhole UHD 620 starter profile',[Windows.Forms.MessageBoxButtons]::OK,[Windows.Forms.MessageBoxIcon]::Information)|Out-Null
    Log 'Displayed Foxhole-specific UHD 620 tuning and repeatable test guidance.'
    return
  }
  $lines=@(
    "Game: $name"
    "Suggested resolution: $resolution"
    "Suggested preset: $preset"
    ''
    'Use in-game graphics options as the starting point:'
    'Shadows: Low or Off'
    'Ambient occlusion and reflections: Off or Low'
    'Anti-aliasing: Off or the lowest option'
    'Textures: Medium if memory use remains stable; otherwise Low'
    'Frame rate: use a stable in-game cap if frame pacing is uneven'
    ''
    'This guide does not edit game files or change graphics settings automatically. Windows has no universal safe interface for changing every game internal graphics options.'
  )
  [Windows.Forms.MessageBox]::Show(($lines -join [Environment]::NewLine),'Per-game graphics guide',[Windows.Forms.MessageBoxButtons]::OK,[Windows.Forms.MessageBoxIcon]::Information)|Out-Null
  Log "Displayed manual graphics guidance for $name ($resolution; $preset)."
}
function DeleteGameProfile {
  $index=$script:gameProfileList.SelectedIndex
  if($index -lt 0 -or $index -ge $script:gameProfiles.Count){return}
  $profile=$script:gameProfiles[$index]
  $answer=[Windows.Forms.MessageBox]::Show("Delete the saved profile for $($profile.ProcessName)? This does not affect a running game.",'Delete game profile',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question)
  if($answer -ne [Windows.Forms.DialogResult]::Yes){return}
  $profiles=@(GetGameProfiles|Where-Object {$_.ProcessName -ine $profile.ProcessName})
  SaveGameProfiles $profiles
  RefreshGameProfiles
  Log "Deleted game profile for $($profile.ProcessName)."
}
function GetRunningGameProcesses {
  $name=[IO.Path]::GetFileNameWithoutExtension($script:game.Text.Trim())
  if($name -notmatch '^[A-Za-z0-9_.-]+$'){return @()}
  return @(Get-Process -Name $name -ErrorAction SilentlyContinue)
}
function RefreshGameProcessStatus {
  if(-not $script:gameProcessStatus){return}
  foreach($key in @($script:gamePriorityRecovery.Keys)){
    $stillRunning=Get-Process -Id ([int]$key) -ErrorAction SilentlyContinue
    if(-not $stillRunning){
      $record=$script:gamePriorityRecovery[[int]$key]
      Log "Game process $($record.ProcessName) PID $key exited; Windows discarded its temporary priority setting."
      $script:gamePriorityRecovery.Remove([int]$key)
    }
  }
  $processes=@(GetRunningGameProcesses)
  if($processes.Count -eq 0){$script:gameProcessStatus.Text='No matching game process currently detected.'}
  else{$script:gameProcessStatus.Text=($processes|ForEach-Object {"$($_.ProcessName) (PID $($_.Id)) — $($_.PriorityClass)"}) -join [Environment]::NewLine}
}
function GamePriority {
  $name=[IO.Path]::GetFileNameWithoutExtension($script:game.Text.Trim())
  if($name -notmatch '^[A-Za-z0-9_.-]+$'){[Windows.Forms.MessageBox]::Show('Enter a valid game process name, without .exe.','Gaming')|Out-Null;return}
  $processes=@(GetRunningGameProcesses)
  if($processes.Count -eq 0){[Windows.Forms.MessageBox]::Show("No running process named $name was found. Start the game first.",'Gaming')|Out-Null;RefreshGameProcessStatus;return}
  $priority=[string]$script:gamePriority.SelectedItem
  if($priority -notin @('Normal','AboveNormal')){$priority='AboveNormal'}
  foreach($process in $processes){
    try{
      $current=Get-Process -Id $process.Id -ErrorAction Stop
      if(-not $script:gamePriorityRecovery.ContainsKey([int]$current.Id)){
        $script:gamePriorityRecovery[[int]$current.Id]=[pscustomobject]@{ProcessName=$current.ProcessName;OriginalPriority=[string]$current.PriorityClass;AppliedPriority=$priority}
      }
      $current.PriorityClass=$priority
      Log "Game profile applied: $($current.ProcessName) PID $($current.Id), $($script:gamePriorityRecovery[[int]$current.Id].OriginalPriority) to $priority."
    }catch{Log "Game priority change failed: $($_.Exception.Message)"}
  }
  RefreshGameProcessStatus
}
function RestoreGamePriorities {
  foreach($key in @($script:gamePriorityRecovery.Keys)){
    $record=$script:gamePriorityRecovery[$key]
    try{
      $process=Get-Process -Id ([int]$key) -ErrorAction Stop
      $original=[System.Enum]::Parse([System.Diagnostics.ProcessPriorityClass],[string]$record.OriginalPriority)
      $process.PriorityClass=$original
      Log "Restored game priority: $($record.ProcessName) PID $key to $($record.OriginalPriority)."
    }catch{Log "Game process PID $key exited or priority restore failed: $($_.Exception.Message)"}
    $script:gamePriorityRecovery.Remove([int]$key)
  }
  RefreshGameProcessStatus
}
$f=New-Object Windows.Forms.Form
$f.Text='UHD 620 Overdrive';$f.Size=New-Object Drawing.Size(940,690);$f.MinimumSize=New-Object Drawing.Size(820,580);$f.StartPosition='CenterScreen'
$f.BackColor=[Drawing.Color]::FromArgb(20,24,32);$f.ForeColor=[Drawing.Color]::Gainsboro

function GetLiveSystemSnapshot {
  $cpuPercent=$null
  $cpuSource='Unavailable'
  try{
    $cpuSample=Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -ErrorAction Stop
    if($null -ne $cpuSample.PercentProcessorTime){$cpuPercent=[Math]::Max(0,[Math]::Min(100,[double]$cpuSample.PercentProcessorTime));$cpuSource='Windows performance provider'}
  }catch{}
  if($null -eq $cpuPercent){
    try{$cpu=Get-CimInstance Win32_Processor -ErrorAction Stop|Select-Object -First 1;if($null -ne $cpu.LoadPercentage){$cpuPercent=[Math]::Max(0,[Math]::Min(100,[double]$cpu.LoadPercentage));$cpuSource='Win32_Processor snapshot (fallback)'}}catch{}
  }
  $memoryPercent=$null;$usedGB=$null;$availableGB=$null;$totalGB=$null
  try{
    $os=Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    $totalKB=[double]$os.TotalVisibleMemorySize;$freeKB=[double]$os.FreePhysicalMemory
    if($totalKB -gt 0){$totalGB=[Math]::Round($totalKB/1MB,2);$availableGB=[Math]::Round($freeKB/1MB,2);$usedGB=[Math]::Round(($totalKB-$freeKB)/1MB,2);$memoryPercent=[Math]::Max(0,[Math]::Min(100,[Math]::Round(100*($totalKB-$freeKB)/$totalKB,1)))}
  }catch{}
  $battery=$null
  try{
    $b=Get-CimInstance Win32_Battery -ErrorAction Stop|Select-Object -First 1
    if($b){$battery=[pscustomobject]@{Name=$b.Name;ChargePercent=$b.EstimatedChargeRemaining;Status=[string]$b.Status;BatteryStatus=$b.BatteryStatus;EstimatedMinutes=$b.EstimatedRunTime}}
  }catch{}
  $power='Unavailable'
  try{$power=((& powercfg.exe /getactivescheme 2>$null) -join ' ').Trim();if(-not $power){$power='Unavailable'}}catch{}
  [pscustomobject]@{Collected=(Get-Date);CpuPercent=$cpuPercent;CpuSource=$cpuSource;MemoryPercent=$memoryPercent;MemoryUsedGB=$usedGB;MemoryAvailableGB=$availableGB;MemoryTotalGB=$totalGB;Battery=$battery;PowerPlan=$power;GpuTelemetry='Not available through this dashboard; no GPU utilization or temperature is inferred.'}
}
function UpdateLiveMonitor {
  if(-not $script:liveCpuValue){return}
  try{
    $snapshot=GetLiveSystemSnapshot
    if($null -ne $snapshot.CpuPercent){
      $script:liveCpuValue.Text=('{0:N0}%' -f $snapshot.CpuPercent)
      $script:liveCpuBar.Value=[int][Math]::Round($snapshot.CpuPercent)
      $script:liveCpuHistory.Add([double]$snapshot.CpuPercent)
      if($script:liveCpuHistory.Count -gt 24){$script:liveCpuHistory.RemoveAt(0)}
    }else{$script:liveCpuValue.Text='Unavailable';$script:liveCpuBar.Value=0}
    if($null -ne $snapshot.MemoryPercent){
      $script:liveMemoryValue.Text=('{0:N1}%  |  {1:N2} / {2:N2} GB used' -f $snapshot.MemoryPercent,$snapshot.MemoryUsedGB,$snapshot.MemoryTotalGB)
      $script:liveMemoryBar.Value=[int][Math]::Round($snapshot.MemoryPercent)
      $script:liveMemoryHistory.Add([double]$snapshot.MemoryPercent)
      if($script:liveMemoryHistory.Count -gt 24){$script:liveMemoryHistory.RemoveAt(0)}
    }else{$script:liveMemoryValue.Text='Unavailable';$script:liveMemoryBar.Value=0}
    if($snapshot.Battery -and $null -ne $snapshot.Battery.ChargePercent){
      $charge=[Math]::Max(0,[Math]::Min(100,[int]$snapshot.Battery.ChargePercent))
      $script:liveBatteryValue.Text=('{0}%  |  {1}  |  {2}' -f $charge,$snapshot.Battery.Status,$snapshot.Battery.Name)
      $script:liveBatteryBar.Value=$charge
      if($snapshot.Battery.EstimatedMinutes -and [int]$snapshot.Battery.EstimatedMinutes -gt 0){$script:liveBatteryValue.Text+='  |  est. '+[int]$snapshot.Battery.EstimatedMinutes+' min'}
    }else{$script:liveBatteryValue.Text='No battery data returned (desktop/provider dependent).';$script:liveBatteryBar.Value=0}
    $script:livePowerValue.Text=$snapshot.PowerPlan
    $script:liveCpuSource.Text=('CPU source: '+$snapshot.CpuSource)
    $script:liveGpuNote.Text=$snapshot.GpuTelemetry
    $script:liveUpdated.Text=('Last updated: '+$snapshot.Collected.ToString('HH:mm:ss'))
    $bars=[char[]]@('▁','▂','▃','▄','▅','▆','▇','█')
    $cpuSpark=if($script:liveCpuHistory.Count){-join @($script:liveCpuHistory|ForEach-Object{$bars[[Math]::Min(7,[Math]::Max(0,[int][Math]::Floor($_/12.51)))]})}else{'Waiting for samples'}
    $memSpark=if($script:liveMemoryHistory.Count){-join @($script:liveMemoryHistory|ForEach-Object{$bars[[Math]::Min(7,[Math]::Max(0,[int][Math]::Floor($_/12.51)))]})}else{'Waiting for samples'}
    $script:liveTrend.Text=("CPU  {0}{1}Memory  {2}{3}" -f $cpuSpark,[Environment]::NewLine,$memSpark,[Environment]::NewLine)
    $script:liveSampleCount.Text=('Rolling trend: latest {0} samples at approximately 2-second intervals.' -f $script:liveCpuHistory.Count)
  }catch{
    $script:liveUpdated.Text=('Refresh failed: '+$_.Exception.Message)
    Log ('Live monitor refresh failed: '+$_.Exception.Message)
  }
}
function SetLiveMonitorRunning([bool]$running) {
  if($running){$script:liveTimer.Start();$script:livePause.Text='Pause updates';UpdateLiveMonitor}
  else{$script:liveTimer.Stop();$script:livePause.Text='Resume updates'}
}

function GetPowerPlanEntries {
  $items=New-Object System.Collections.Generic.List[object]
  $output=& powercfg.exe /list 2>&1
  if($LASTEXITCODE -ne 0){throw "powercfg /list failed: $($output -join ' ')"}
  foreach($line in $output){
    if([string]$line -match '([A-Fa-f0-9]{8}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{12})\s+\((.*?)\)(\s+\*)?'){
      $items.Add([pscustomobject]@{Name=$matches[2].Trim();Guid=$matches[1];Active=([string]$line -match '\*')})
    }
  }
  return $items
}
function RefreshPowerPlans {
  $script:powerPlanList.Items.Clear()
  $script:powerPlans=@(GetPowerPlanEntries)
  foreach($plan in $script:powerPlans){
    $suffix=if($plan.Active){' [ACTIVE]'}else{''}
    [void]$script:powerPlanList.Items.Add("$($plan.Name)$suffix  —  $($plan.Guid)")
  }
  $script:powerPlanStatus.Text="Detected $($script:powerPlans.Count) available power plan(s)."
}
function SetSelectedPowerPlan {
  $index=$script:powerPlanList.SelectedIndex
  if($index -lt 0 -or $index -ge $script:powerPlans.Count){
    [Windows.Forms.MessageBox]::Show('Select a power plan first.','Power plan')|Out-Null;return
  }
  $plan=$script:powerPlans[$index]
  if($plan.Active){[Windows.Forms.MessageBox]::Show('That power plan is already active.','Power plan')|Out-Null;return}
  $message="Activate '$($plan.Name)'? This changes only the active Windows power plan. High-performance plans can increase heat, fan noise, and battery use."
  if([Windows.Forms.MessageBox]::Show($message,'Confirm power plan change',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning) -ne [Windows.Forms.DialogResult]::Yes){return}
  try{
    $recovery=Join-Path $Root 'PowerPlanRecovery.json'
    if(-not (Test-Path -LiteralPath $recovery)){
      $active=@($script:powerPlans|Where-Object Active|Select-Object -First 1)
      if($active.Count -eq 0){throw 'Could not identify the current active power plan; no change was made.'}
      [pscustomobject]@{PreviousGuid=$active[0].Guid;PreviousName=$active[0].Name;RecordedAt=(Get-Date).ToString('o')}|ConvertTo-Json -Depth 3|Set-Content -LiteralPath $recovery -Encoding UTF8
    }
    & powercfg.exe /setactive $plan.Guid
    if($LASTEXITCODE -ne 0){throw "Windows rejected the power plan change (exit code $LASTEXITCODE)."}
    $verified=@(GetPowerPlanEntries|Where-Object { $_.Active -and $_.Guid -eq $plan.Guid })
    if($verified.Count -ne 1){throw 'Windows did not confirm the selected plan as active. The recovery record was kept.'}
    Log "Activated and verified power plan $($plan.Name) ($($plan.Guid)); original plan saved for restore."
    RefreshPowerPlans
  }catch{
    Log "Power plan change failed: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Power plan change failed')|Out-Null
  }
}
function RestorePowerPlan {
  $recovery=Join-Path $Root 'PowerPlanRecovery.json'
  if(-not (Test-Path -LiteralPath $recovery)){
    [Windows.Forms.MessageBox]::Show('No saved previous power plan was found.','Restore power plan')|Out-Null;return
  }
  try{
    $data=Get-Content -LiteralPath $recovery -Raw|ConvertFrom-Json
    $savedGuid=[string]$data.PreviousGuid
    try{$parsedGuid=[guid]::Parse($savedGuid)}catch{throw 'The saved power-plan identifier is invalid; recovery was blocked.'}
    $available=@(GetPowerPlanEntries)
    $match=@($available|Where-Object { $_.Guid -eq $parsedGuid.ToString() })
    if($match.Count -eq 0){throw 'The previously active power plan is no longer installed. It was not recreated or modified.'}
    if([Windows.Forms.MessageBox]::Show("Restore '$($data.PreviousName)' as the active plan?",'Restore power plan',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question) -ne [Windows.Forms.DialogResult]::Yes){return}
    $guidText=$parsedGuid.ToString()
    & powercfg.exe /setactive $guidText
    if($LASTEXITCODE -ne 0){throw "Windows rejected the restore operation (exit code $LASTEXITCODE)."}
    $verified=@(GetPowerPlanEntries|Where-Object { $_.Active -and $_.Guid -eq $guidText })
    if($verified.Count -ne 1){throw 'Windows did not confirm the original plan as active. The recovery file was kept.'}
    Remove-Item -LiteralPath $recovery -Force
    Log "Restored and verified previous power plan $($data.PreviousName) ($($parsedGuid.ToString()))."
    RefreshPowerPlans
  }catch{
    Log "Power plan restore failed: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Power plan restore failed')|Out-Null
  }
}

$h=New-Object Windows.Forms.Label;$h.Text='UHD 620 OVERDRIVE  |  PERFORMANCE • PRIVACY • CONTROL';$h.Font=New-Object Drawing.Font('Segoe UI',15);$h.ForeColor=[Drawing.Color]::DeepSkyBlue;$h.Location='20,15';$h.Size='850,35';$f.Controls.Add($h)
$t=New-Object Windows.Forms.TabControl;$t.Location='20,60';$t.Size='880,510';$t.Anchor='Top,Bottom,Left,Right';$f.Controls.Add($t)
function Tab($name){$p=New-Object Windows.Forms.TabPage;$p.Text=$name;$p.BackColor=[Drawing.Color]::FromArgb(29,35,45);$p.ForeColor=[Drawing.Color]::Gainsboro;$t.TabPages.Add($p)|Out-Null;return $p}
function Btn($p,$label,$x,$y,$w=180){$b=New-Object Windows.Forms.Button;$b.Text=$label;$b.Location=New-Object Drawing.Point($x,$y);$b.Size=New-Object Drawing.Size($w,38);$b.BackColor=[Drawing.Color]::FromArgb(45,91,130);$b.ForeColor='White';$p.Controls.Add($b);return $b}
$home=Tab 'Dashboard'
$intro=New-Object Windows.Forms.Label;$intro.Text='Scan first. Review changes before applying the full optimization.';$intro.Location='20,18';$intro.Size='800,30';$home.Controls.Add($intro)
$scan=Btn $home 'Scan hardware' 20 65
$full=Btn $home 'FULL OPTIMIZATION' 215 65 220
$export=Btn $home 'Export report' 450 65
$script:diag=New-Object Windows.Forms.TextBox;$script:diag.Multiline=$true;$script:diag.ReadOnly=$true;$script:diag.ScrollBars='Vertical';$script:diag.Font=New-Object Drawing.Font('Consolas',9);$script:diag.Location='20,120';$script:diag.Size='820,320';$script:diag.Anchor='Top,Bottom,Left,Right';$home.Controls.Add($script:diag)
$live=Tab 'Live Monitor'
$liveIntro=New-Object Windows.Forms.Label;$liveIntro.Text='Read-only system snapshot, refreshed about every 2 seconds. Trends show recent samples from this app session.';$liveIntro.Location='20,12';$liveIntro.Size='820,38';$live.Controls.Add($liveIntro)
$liveCpuLabel=New-Object Windows.Forms.Label;$liveCpuLabel.Text='Total CPU load:';$liveCpuLabel.Location='20,65';$liveCpuLabel.Size='150,24';$live.Controls.Add($liveCpuLabel)
$script:liveCpuValue=New-Object Windows.Forms.Label;$script:liveCpuValue.Text='Waiting...';$script:liveCpuValue.Location='190,65';$script:liveCpuValue.Size='250,24';$live.Controls.Add($script:liveCpuValue)
$script:liveCpuBar=New-Object Windows.Forms.ProgressBar;$script:liveCpuBar.Location='20,92';$script:liveCpuBar.Size='790,22';$script:liveCpuBar.Maximum=100;$live.Controls.Add($script:liveCpuBar)
$script:liveCpuSource=New-Object Windows.Forms.Label;$script:liveCpuSource.Text='CPU source: waiting';$script:liveCpuSource.Location='20,118';$script:liveCpuSource.Size='790,22';$live.Controls.Add($script:liveCpuSource)
$liveMemLabel=New-Object Windows.Forms.Label;$liveMemLabel.Text='System memory:';$liveMemLabel.Location='20,155';$liveMemLabel.Size='150,24';$live.Controls.Add($liveMemLabel)
$script:liveMemoryValue=New-Object Windows.Forms.Label;$script:liveMemoryValue.Text='Waiting...';$script:liveMemoryValue.Location='190,155';$script:liveMemoryValue.Size='600,24';$live.Controls.Add($script:liveMemoryValue)
$script:liveMemoryBar=New-Object Windows.Forms.ProgressBar;$script:liveMemoryBar.Location='20,182';$script:liveMemoryBar.Size='790,22';$script:liveMemoryBar.Maximum=100;$live.Controls.Add($script:liveMemoryBar)
$liveBatteryLabel=New-Object Windows.Forms.Label;$liveBatteryLabel.Text='Battery:';$liveBatteryLabel.Location='20,220';$liveBatteryLabel.Size='150,24';$live.Controls.Add($liveBatteryLabel)
$script:liveBatteryValue=New-Object Windows.Forms.Label;$script:liveBatteryValue.Text='Waiting...';$script:liveBatteryValue.Location='190,220';$script:liveBatteryValue.Size='600,24';$live.Controls.Add($script:liveBatteryValue)
$script:liveBatteryBar=New-Object Windows.Forms.ProgressBar;$script:liveBatteryBar.Location='20,247';$script:liveBatteryBar.Size='790,22';$script:liveBatteryBar.Maximum=100;$live.Controls.Add($script:liveBatteryBar)
$livePowerLabel=New-Object Windows.Forms.Label;$livePowerLabel.Text='Active power plan:';$livePowerLabel.Location='20,285';$livePowerLabel.Size='150,24';$live.Controls.Add($livePowerLabel)
$script:livePowerValue=New-Object Windows.Forms.Label;$script:livePowerValue.Text='Waiting...';$script:livePowerValue.Location='190,285';$script:livePowerValue.Size='620,45';$live.Controls.Add($script:livePowerValue)
$liveTrendLabel=New-Object Windows.Forms.Label;$liveTrendLabel.Text='Recent trend:';$liveTrendLabel.Location='20,335';$liveTrendLabel.Size='150,24';$live.Controls.Add($liveTrendLabel)
$script:liveTrend=New-Object Windows.Forms.TextBox;$script:liveTrend.Multiline=$true;$script:liveTrend.ReadOnly=$true;$script:liveTrend.Font=New-Object Drawing.Font('Consolas',11);$script:liveTrend.Location='190,330';$script:liveTrend.Size='620,60';$live.Controls.Add($script:liveTrend)
$script:liveSampleCount=New-Object Windows.Forms.Label;$script:liveSampleCount.Text='Rolling trend: waiting for samples.';$script:liveSampleCount.Location='20,400';$script:liveSampleCount.Size='790,22';$live.Controls.Add($script:liveSampleCount)
$script:liveGpuNote=New-Object Windows.Forms.Label;$script:liveGpuNote.Text='GPU telemetry unavailable.';$script:liveGpuNote.Location='20,425';$script:liveGpuNote.Size='790,35';$live.Controls.Add($script:liveGpuNote)
$liveRefresh=Btn $live 'Refresh now' 20 465 160;$liveRefresh.Add_Click({UpdateLiveMonitor})
$script:livePause=Btn $live 'Pause updates' 195 465 170;$live.Controls.Add($script:livePause);$script:livePause.Add_Click({SetLiveMonitorRunning (-not $script:liveTimer.Enabled)})
$script:liveUpdated=New-Object Windows.Forms.Label;$script:liveUpdated.Text='Last updated: not yet';$script:liveUpdated.Location='390,473';$script:liveUpdated.Size='420,24';$live.Controls.Add($script:liveUpdated)
$script:liveCpuHistory=New-Object 'System.Collections.Generic.List[double]'
$script:liveMemoryHistory=New-Object 'System.Collections.Generic.List[double]'
$script:liveTimer=New-Object Windows.Forms.Timer;$script:liveTimer.Interval=2000;$script:liveTimer.Add_Tick({UpdateLiveMonitor})
$script:liveTimer.Start()
UpdateLiveMonitor

$privacy=Tab 'Privacy & AI'
$pt=New-Object Windows.Forms.Label;$pt.Text='Toggle optional per-user privacy and interface preferences. Windows build and hardware are informational; Recall is not supported on this UHD 620-class PC.';$pt.Location='20,12';$pt.Size='800,42';$privacy.Controls.Add($pt)
$sb=Btn $privacy 'Refresh status' 20 58 180;$sb.Add_Click({[void](ScanPrivacyFeatures);SyncPrivacyToggles;RefreshBackupList})
$script:privacyToggles=@{}
$toggleDefs=@(
  @{Key='Advertising ID';Text='Disable advertising ID';X=20;Y=108;W=240},
  @{Key='Tailored experiences';Text='Disable tailored experiences';X=280;Y=108;W=260},
  @{Key='Content suggestions';Text='Disable consumer suggestions';X=550;Y=108;W=260},
  @{Key='Widgets icon';Text='Hide Widgets taskbar icon';X=20;Y=145;W=240},
  @{Key='Copilot policy';Text='Block Copilot (policy, if supported)';X=280;Y=145;W=360},
  @{Key='Windows tips';Text='Disable Windows tips';X=20;Y=182;W=240},
  @{Key='Suggested app installs';Text='Block suggested app installs';X=280;Y=182;W=260},
  @{Key='Settings suggestions';Text='Disable Settings suggestions';X=550;Y=182;W=260}
)
foreach($def in $toggleDefs){
  $cb=New-Object Windows.Forms.CheckBox;$cb.Text=$def.Text;$cb.Location=New-Object Drawing.Point($def.X,$def.Y);$cb.Size=New-Object Drawing.Size($def.W,28);$cb.ForeColor=[Drawing.Color]::Gainsboro;$cb.BackColor=[Drawing.Color]::FromArgb(29,35,45);$privacy.Controls.Add($cb)
  $script:privacyToggles[$def.Key]=$cb
  $key=$def.Key
  $cb.Add_CheckedChanged({
    param($sender,$eventArgs)
    if($script:loadingPrivacyToggles){return}
    try{
      if(ApplyPrivacyToggle $key $sender.Checked){RefreshBackupList}
      else{$script:loadingPrivacyToggles=$true;SyncPrivacyToggles;$script:loadingPrivacyToggles=$false}
    }catch{
      Log "Privacy toggle failed ($key): $($_.Exception.Message)"
      [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Toggle failed')|Out-Null
      $script:loadingPrivacyToggles=$true;SyncPrivacyToggles;$script:loadingPrivacyToggles=$false
    }
  }.GetNewClosure())
}
$script:loadingPrivacyToggles=$true
SyncPrivacyToggles
$script:loadingPrivacyToggles=$false
$note=New-Object Windows.Forms.Label;$note.Text='Widgets control: hides/shows its taskbar icon only. Copilot policy is edition/build dependent and does not uninstall the app. Recall/NPU and Windows build are information-only.';$note.Location='20,218';$note.Size='800,42';$privacy.Controls.Add($note)
$script:featureList=New-Object Windows.Forms.ListBox;$script:featureList.Location='20,265';$script:featureList.Size='800,80';$script:featureList.Anchor='Top,Left,Right';$privacy.Controls.Add($script:featureList)
$script:backupList=New-Object Windows.Forms.ListBox;$script:backupList.Location='20,355';$script:backupList.Size='800,80';$script:backupList.Anchor='Top,Bottom,Left,Right';$privacy.Controls.Add($script:backupList)
$rb=Btn $privacy 'Restore selected backup' 20 455 220;$rb.Add_Click({RestoreSelectedBackup})
$rf=Btn $privacy 'Refresh backups' 255 455 180;$rf.Add_Click({RefreshBackupList})
$aiTab=Tab 'AI Controls'
$aiIntro=New-Object Windows.Forms.Label
$aiIntro.Text='Manage documented Windows AI policies individually. Device-only controls are reported, not changed. Third-party AI apps require their own uninstall or settings workflow.'
$aiIntro.Location='20,12';$aiIntro.Size='820,42';$aiTab.Controls.Add($aiIntro)
$aiScan=Btn $aiTab 'Scan AI features' 20 62 180;$aiScan.Add_Click({[void](GetAIControlReport);SyncAIToggles})
$aiApps=Btn $aiTab 'Open installed apps' 215 62 190;$aiApps.Add_Click({Start-Process 'ms-settings:appsfeatures'})
$script:aiToggles=@{}
$script:loadingAIToggles=$true
$aiDefs=@(
  @{Key='Windows Copilot (legacy policy)';Text='Disable legacy Windows Copilot policy';X=20;Y=108;W=280},
  @{Key='Click to Do';Text='Disable Click to Do';X=320;Y=108;W=220},
  @{Key='Recall snapshot saving';Text='Disable Recall snapshot saving';X=550;Y=108;W=270}
)
foreach($def in $aiDefs){
  $cb=New-Object Windows.Forms.CheckBox
  $cb.Text=$def.Text;$cb.Location=New-Object Drawing.Point($def.X,$def.Y);$cb.Size=New-Object Drawing.Size($def.W,30)
  $cb.ForeColor=[Drawing.Color]::Gainsboro;$cb.BackColor=[Drawing.Color]::FromArgb(29,35,45);$aiTab.Controls.Add($cb)
  $script:aiToggles[$def.Key]=$cb
  $key=$def.Key
  $cb.Add_CheckedChanged({
    param($sender,$eventArgs)
    if($script:loadingAIToggles){return}
    try{
      if(-not (ApplyAIToggle $key $sender.Checked)){
        $script:loadingAIToggles=$true;SyncAIToggles;$script:loadingAIToggles=$false
      }
    }catch{
      Log "AI toggle failed ($key): $($_.Exception.Message)"
      [Windows.Forms.MessageBox]::Show($_.Exception.Message,'AI control failed')|Out-Null
      $script:loadingAIToggles=$true;SyncAIToggles;$script:loadingAIToggles=$false
    }
  }.GetNewClosure())
}
$script:loadingAIToggles=$true
SyncAIToggles
$script:loadingAIToggles=$false
$aiCaution=New-Object Windows.Forms.Label
$aiCaution.Text='Important: the legacy Copilot policy is deprecated and does not reliably disable the newer Copilot app. Recall policy can delete existing snapshots. Paint and Notepad AI controls are machine-wide policies and are shown in the scan only; no elevation or machine-wide registry changes are attempted.'
$aiCaution.Location='20,150';$aiCaution.Size='820,55';$aiTab.Controls.Add($aiCaution)
$script:aiReportList=New-Object Windows.Forms.ListBox
$script:aiReportList.Location='20,215';$script:aiReportList.Size='820,310';$script:aiReportList.Anchor='Top,Bottom,Left,Right';$aiTab.Controls.Add($script:aiReportList)
[void](GetAIControlReport)

$storageTab=Tab 'Storage'
$storageIntro=New-Object Windows.Forms.Label
$storageIntro.Text='Review fixed-drive capacity, free space, Windows-reported disk type and provider-reported health. No files are deleted.'
$storageIntro.Location='20,12';$storageIntro.Size='820,42';$storageTab.Controls.Add($storageIntro)
$storageRefresh=Btn $storageTab 'Scan drives' 20 60 180;$storageRefresh.Add_Click({UpdateStorageHealthReport})
$script:storageUpdated=New-Object Windows.Forms.Label;$script:storageUpdated.Text='Not scanned yet';$script:storageUpdated.Location='220,68';$script:storageUpdated.Size='600,24';$storageTab.Controls.Add($script:storageUpdated)
$script:storageOutput=New-Object Windows.Forms.TextBox
$script:storageOutput.Multiline=$true;$script:storageOutput.ReadOnly=$true;$script:storageOutput.ScrollBars='Vertical'
$script:storageOutput.Font=New-Object Drawing.Font('Consolas',9)
$script:storageOutput.Location='20,115';$script:storageOutput.Size='820,430';$script:storageOutput.Anchor='Top,Bottom,Left,Right';$storageTab.Controls.Add($script:storageOutput)
UpdateStorageHealthReport

$maintenanceTab=Tab 'Maintenance'
$maintenanceIntro=New-Object Windows.Forms.Label
$maintenanceIntro.Text='Shortcuts to built-in Windows maintenance tools. Checks open in separate windows; nothing runs automatically at startup.'
$maintenanceIntro.Location='20,12';$maintenanceIntro.Size='820,42';$maintenanceTab.Controls.Add($maintenanceIntro)
$storageSettings=Btn $maintenanceTab 'Windows Storage settings' 20 70 230
$storageSettings.Add_Click({OpenMaintenancePage 'ms-settings:storagesense' 'Storage settings'})
$windowsUpdate=Btn $maintenanceTab 'Windows Update settings' 270 70 230
$windowsUpdate.Add_Click({OpenMaintenancePage 'ms-settings:windowsupdate' 'Windows Update'})
$diskCleanup=Btn $maintenanceTab 'Open Disk Cleanup' 520 70 200
$diskCleanup.Add_Click({OpenDiskCleanup})
$maintenanceNote=New-Object Windows.Forms.Label
$maintenanceNote.Text='Integrity checks (read-only): SFC VerifyOnly checks protected system files without repairing them. DISM CheckHealth checks whether component-store corruption has already been flagged. DISM ScanHealth performs a deeper scan and can take time.'
$maintenanceNote.Location='20,135';$maintenanceNote.Size='810,65';$maintenanceTab.Controls.Add($maintenanceNote)
$sfcVerify=Btn $maintenanceTab 'Run SFC verify-only' 20 220 220
$sfcVerify.Add_Click({StartMaintenanceCheck 'SFC Verify'})
$dismCheck=Btn $maintenanceTab 'DISM CheckHealth' 260 220 220
$dismCheck.Add_Click({StartMaintenanceCheck 'DISM Check'})
$dismScan=Btn $maintenanceTab 'DISM ScanHealth' 500 220 220
$dismScan.Add_Click({StartMaintenanceCheck 'DISM Scan'})
$maintenanceSafety=New-Object Windows.Forms.Label
$maintenanceSafety.Text='Each command asks for confirmation and requests elevation in a separate Command Prompt. These buttons do not run SFC /scannow, DISM /RestoreHealth, driver cleanup, registry cleaning, or automatic deletion. Read the output; close the command window when finished.'
$maintenanceSafety.Location='20,285';$maintenanceSafety.Size='810,85';$maintenanceTab.Controls.Add($maintenanceSafety)

$processTab=Tab 'Processes'
$processIntro=New-Object Windows.Forms.Label;$processIntro.Text='Inspect running processes, RAM use, CPU time, publisher and executable path. This tab is read-only; close applications normally. System and service processes are protected.';$processIntro.Location='20,15';$processIntro.Size='820,45';$processTab.Controls.Add($processIntro)
$processAnalyze=Btn $processTab 'Open process analyzer' 20 75 230;$processAnalyze.Add_Click({ShowProcessResourceAnalyzer})
$processNote=New-Object Windows.Forms.Label;$processNote.Text='RAM is a point-in-time working-set estimate. CPU seconds are cumulative since process start, not a live CPU percentage or proof of a bottleneck.';$processNote.Location='20,125';$processNote.Size='820,42';$processTab.Controls.Add($processNote)

$startup=Tab 'Startup'
$stIntro=New-Object Windows.Forms.Label;$stIntro.Text='Review apps configured to launch at sign-in. Disable/restore applies only to current-user Run entries; machine-wide and Startup-folder items are view-only.';$stIntro.Location='20,12';$stIntro.Size='820,42';$startup.Controls.Add($stIntro)
$stAnalyze=Btn $startup 'Analyze startup impact' 225 60 220;$stAnalyze.Add_Click({ShowStartupImpactAnalyzer})
$stRefresh=Btn $startup 'Refresh startup list' 20 60 190;$stRefresh.Add_Click({RefreshStartupList})
$script:startupList=New-Object Windows.Forms.ListBox;$script:startupList.Location='20,110';$script:startupList.Size='820,125';$script:startupList.Anchor='Top,Left,Right';$startup.Controls.Add($script:startupList)
$stDisable=Btn $startup 'Disable selected' 20 245 190;$stDisable.Add_Click({DisableSelectedStartup})
$script:disabledStartupList=New-Object Windows.Forms.ListBox;$script:disabledStartupList.Location='20,315';$script:disabledStartupList.Size='820,90';$script:disabledStartupList.Anchor='Top,Bottom,Left,Right';$startup.Controls.Add($script:disabledStartupList)
$stEnable=Btn $startup 'Re-enable selected' 20 420 190;$stEnable.Add_Click({EnableSelectedStartup})
$stNote=New-Object Windows.Forms.Label;$stNote.Text='No services are stopped, no tasks are deleted, and Windows security/update components are not touched.';$stNote.Location='230,425';$stNote.Size='600,30';$startup.Controls.Add($stNote)
$tasksTab=Tab 'Scheduled Tasks'
$taskIntro=New-Object Windows.Forms.Label;$taskIntro.Text='Review scheduled tasks. Microsoft tasks are protected and view-only; only third-party/custom tasks can be disabled. Disabling may affect updates or app maintenance.';$taskIntro.Location='20,12';$taskIntro.Size='820,42';$tasksTab.Controls.Add($taskIntro)
$taskRefresh=Btn $tasksTab 'Refresh task list' 20 60 190;$taskRefresh.Add_Click({RefreshTaskList})
$script:taskList=New-Object Windows.Forms.ListBox;$script:taskList.Location='20,110';$script:taskList.Size='820,125';$script:taskList.Anchor='Top,Left,Right';$tasksTab.Controls.Add($script:taskList)
$taskDisable=Btn $tasksTab 'Disable selected task' 20 245 210;$taskDisable.Add_Click({DisableSelectedTask})
$script:taskRecoveryList=New-Object Windows.Forms.ListBox;$script:taskRecoveryList.Location='20,315';$script:taskRecoveryList.Size='820,90';$script:taskRecoveryList.Anchor='Top,Bottom,Left,Right';$tasksTab.Controls.Add($script:taskRecoveryList)
$taskRestore=Btn $tasksTab 'Restore selected task' 20 420 210;$taskRestore.Add_Click({RestoreSelectedTask})
$taskNote=New-Object Windows.Forms.Label;$taskNote.Text='Only the enabled/disabled state is changed. Task definitions are not edited or deleted.';$taskNote.Location='250,425';$taskNote.Size='570,30';$tasksTab.Controls.Add($taskNote)

$powerTab=Tab 'Power Plan'
$powerIntro=New-Object Windows.Forms.Label;$powerIntro.Text='Choose an existing Windows power plan. The tool does not edit CPU boost, voltage, processor limits, or hidden power settings.';$powerIntro.Location='20,15';$powerIntro.Size='820,42';$powerTab.Controls.Add($powerIntro)
$powerRefresh=Btn $powerTab 'Refresh plans' 20 70 170;$powerRefresh.Add_Click({try{RefreshPowerPlans}catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Power plan scan failed')|Out-Null}})
$script:powerPlanList=New-Object Windows.Forms.ListBox;$script:powerPlanList.Location='20,125';$script:powerPlanList.Size='820,210';$script:powerPlanList.Anchor='Top,Bottom,Left,Right';$powerTab.Controls.Add($script:powerPlanList)
$powerApply=Btn $powerTab 'Activate selected plan' 20 355 210;$powerApply.Add_Click({SetSelectedPowerPlan})
$powerRestore=Btn $powerTab 'Restore previous plan' 245 355 210;$powerRestore.Add_Click({RestorePowerPlan})
$script:powerPlanStatus=New-Object Windows.Forms.Label;$script:powerPlanStatus.Text='Power plan inventory not loaded.';$script:powerPlanStatus.Location='20,415';$script:powerPlanStatus.Size='800,30';$powerTab.Controls.Add($script:powerPlanStatus)
$powerNote=New-Object Windows.Forms.Label;$powerNote.Text='A high-performance plan may increase heat, fan noise, and battery drain. Only existing plans are selected; the original active plan is saved before the first switch.';$powerNote.Location='20,450';$powerNote.Size='800,42';$powerTab.Controls.Add($powerNote)

$gamingSessionTab=Tab 'Gaming Session'
$gamingSessionIntro=New-Object Windows.Forms.Label
$gamingSessionIntro.Text='Start a reversible gaming session. The tool can switch only to an existing Windows power plan and records the original plan before making a change.'
$gamingSessionIntro.Location='20,15';$gamingSessionIntro.Size='820,48';$gamingSessionTab.Controls.Add($gamingSessionIntro)
$gamingSessionPlanLabel=New-Object Windows.Forms.Label
$gamingSessionPlanLabel.Text='Power plan for this session:'
$gamingSessionPlanLabel.Location='20,80';$gamingSessionPlanLabel.Size='240,22';$gamingSessionTab.Controls.Add($gamingSessionPlanLabel)
$script:gamingSessionPlan=New-Object Windows.Forms.ComboBox
$script:gamingSessionPlan.DropDownStyle='DropDownList';$script:gamingSessionPlan.Location='20,108';$script:gamingSessionPlan.Size='540,28';$gamingSessionTab.Controls.Add($script:gamingSessionPlan)
$script:gamingSessionStart=Btn $gamingSessionTab 'Start gaming session' 20 160 220
$script:gamingSessionStart.Add_Click({StartGamingSession})
$script:gamingSessionEnd=Btn $gamingSessionTab 'End and restore' 255 160 190
$script:gamingSessionEnd.Enabled=$false;$script:gamingSessionEnd.Add_Click({RestoreGamingSession})
$script:gamingSessionRecover=Btn $gamingSessionTab 'Recover previous session' 460 160 230
$script:gamingSessionRecover.Enabled=$false;$script:gamingSessionRecover.Add_Click({RestoreGamingSession})
$script:gamingSessionStatus=New-Object Windows.Forms.Label
$script:gamingSessionStatus.Text='Loading available power plans...'
$script:gamingSessionStatus.Location='20,215';$script:gamingSessionStatus.Size='820,55';$gamingSessionTab.Controls.Add($script:gamingSessionStatus)
$gamingSessionSafety=New-Object Windows.Forms.Label
$gamingSessionSafety.Text='This feature does not terminate apps, change process priority, disable Defender/Firewall/Windows Update, edit game files, alter CPU clocks or voltage, or promise higher FPS. High-performance plans can increase heat, fan noise and battery drain. If the app closes unexpectedly, the saved recovery button can restore the original plan next time.'
$gamingSessionSafety.Location='20,285';$gamingSessionSafety.Size='820,110';$gamingSessionTab.Controls.Add($gamingSessionSafety)
$script:gamingSessionActive=$false
RefreshGamingSessionPlans
$gamingSessionTab.Add_VisibleChanged({if($gamingSessionTab.Visible){try{RefreshGamingSessionPlans}catch{$script:gamingSessionStatus.Text=$_.Exception.Message}}})
$gaming=Tab 'Gaming'
$gl=New-Object Windows.Forms.Label;$gl.Text='Game process name (without .exe):';$gl.Location='20,20';$gl.Size='500,22';$gaming.Controls.Add($gl)
$script:game=New-Object Windows.Forms.TextBox;$script:game.Location='20,45';$script:game.Size='260,25';$gaming.Controls.Add($script:game)
$gpl=New-Object Windows.Forms.Label;$gpl.Text='Priority:';$gpl.Location='300,20';$gpl.Size='80,22';$gaming.Controls.Add($gpl)
$script:gamePriority=New-Object Windows.Forms.ComboBox;$script:gamePriority.DropDownStyle='DropDownList';$script:gamePriority.Items.AddRange([object[]]@('Normal','AboveNormal'));$script:gamePriority.SelectedItem='AboveNormal';$script:gamePriority.Location='300,45';$script:gamePriority.Size='150,25';$gaming.Controls.Add($script:gamePriority)
$foxholeProfile=Btn $gaming 'Load Foxhole profile' 20 90 200;$foxholeProfile.Add_Click({LoadFoxholeOptimizationProfile})
$gb=Btn $gaming 'Apply to running game' 235 90 200;$gb.Add_Click({GamePriority})
$gs=Btn $gaming 'Save / update profile' 450 90 200;$gs.Add_Click({SaveGameProfile})
$gr=Btn $gaming 'Restore changed priorities' 665 90 190;$gr.Add_Click({RestoreGamePriorities})
$script:gameProcessStatus=New-Object Windows.Forms.Label;$script:gameProcessStatus.Text='No matching game process currently detected.';$script:gameProcessStatus.Location='20,135';$script:gameProcessStatus.Size='800,55';$gaming.Controls.Add($script:gameProcessStatus)
$gResLabel=New-Object Windows.Forms.Label;$gResLabel.Text='Suggested resolution:';$gResLabel.Location='20,200';$gResLabel.Size='150,22';$gaming.Controls.Add($gResLabel)
$script:gameResolution=New-Object Windows.Forms.ComboBox;$script:gameResolution.DropDownStyle='DropDownList';$script:gameResolution.Items.AddRange([object[]]@('1280x720','1366x768','1600x900','Native / game default'));$script:gameResolution.SelectedItem='1280x720';$script:gameResolution.Location='20,225';$script:gameResolution.Size='190,25';$gaming.Controls.Add($script:gameResolution)
$gPresetLabel=New-Object Windows.Forms.Label;$gPresetLabel.Text='Graphics preset:';$gPresetLabel.Location='235,200';$gPresetLabel.Size='130,22';$gaming.Controls.Add($gPresetLabel)
$script:gameGraphicsPreset=New-Object Windows.Forms.ComboBox;$script:gameGraphicsPreset.DropDownStyle='DropDownList';$script:gameGraphicsPreset.Items.AddRange([object[]]@('Low','Balanced'));$script:gameGraphicsPreset.SelectedItem='Low';$script:gameGraphicsPreset.Location='235,225';$script:gameGraphicsPreset.Size='150,25';$gaming.Controls.Add($script:gameGraphicsPreset)
$gGuide=Btn $gaming 'Show graphics guide' 410 220 200;$gGuide.Add_Click({ShowGameGraphicsGuide})
$gDetect=Btn $gaming 'Detect running apps' 625 220 200;$gDetect.Add_Click({ShowDetectedGamesDialog})
$gFrameCapture=Btn $gaming 'Frame pacing capture' 690 290 170;$gFrameCapture.Add_Click({ShowFramePacingAnalyzer})
$gFrameHistory=Btn $gaming 'Frame pacing compare' 690 335 170;$gFrameHistory.Add_Click({ShowFramePacingComparison})
$gMonitor=Btn $gaming 'Performance monitor' 690 380 170;$gMonitor.Add_Click({ShowGamePerformanceMonitor})
$gHistory=Btn $gaming 'Performance history' 690 420 170;$gHistory.Add_Click({ShowGamePerformanceHistory})
$gAdvisor=Btn $gaming 'Optimization advisor' 690 460 170;$gAdvisor.Add_Click({ShowGameOptimizationAdvisor})
$gFrame=Btn $gaming 'Frame pacing analyzer' 20 510 190;$gFrame.Add_Click({ShowFramePacingAnalyzer})
$gFrameHistory=Btn $gaming 'Compare frame captures' 225 510 190;$gFrameHistory.Add_Click({ShowFramePacingComparison})
$gpl2=New-Object Windows.Forms.Label;$gpl2.Text='Saved game profiles:';$gpl2.Location='20,265';$gpl2.Size='300,22';$gaming.Controls.Add($gpl2)
$script:gameProfileList=New-Object Windows.Forms.ListBox;$script:gameProfileList.Location='20,290';$script:gameProfileList.Size='420,145';$script:gameProfileList.Anchor='Top,Left,Right';$gaming.Controls.Add($script:gameProfileList)
$script:gameProfileList.Add_SelectedIndexChanged({[void](SelectGameProfile)})
$gload=Btn $gaming 'Load selected' 465 290 180;$gload.Add_Click({[void](SelectGameProfile)})
$gdel=Btn $gaming 'Delete selected' 465 335 180;$gdel.Add_Click({DeleteGameProfile})
$grefresh=Btn $gaming 'Refresh profiles / process' 465 380 210;$grefresh.Add_Click({RefreshGameProfiles;RefreshGameProcessStatus})
$script:gameProfileStatus=New-Object Windows.Forms.Label;$script:gameProfileStatus.Text='Profiles apply only when you press Apply.';$script:gameProfileStatus.Location='20,438';$script:gameProfileStatus.Size='800,22';$gaming.Controls.Add($script:gameProfileStatus)
$gn=New-Object Windows.Forms.Label;$gn.Text='Detection lists visible app windows, not verified games. Select the correct process manually. Graphics settings remain recommendations; no game files are edited.';$gn.Location='20,462';$gn.Size='820,35';$gaming.Controls.Add($gn)
$script:gamePriorityRecovery=@{}
$script:gameProfiles=@()
$script:detectedGameCandidates=@()
RefreshGameProfiles
$script:gameMonitor=New-Object Windows.Forms.Timer;$script:gameMonitor.Interval=2500
$script:gameMonitor.Add_Tick({RefreshGameProcessStatus})
$script:gameMonitor.Start()
$gpuTab=Tab 'GPU Compatibility'
$gpuRefresh=Btn $gpuTab 'Refresh graphics report' 20 20 220;$gpuRefresh.Add_Click({RefreshGraphicsCompatibility})
$gpuHint=New-Object Windows.Forms.Label;$gpuHint.Text='Read-only adapter and driver checks plus conservative game-setting guidance. No driver, registry, clock, voltage or VRAM changes are made.';$gpuHint.Location='20,70';$gpuHint.Size='830,45';$gpuTab.Controls.Add($gpuHint)
$script:gpuOutput=New-Object Windows.Forms.TextBox;$script:gpuOutput.Multiline=$true;$script:gpuOutput.ReadOnly=$true;$script:gpuOutput.ScrollBars='Vertical';$script:gpuOutput.Font=New-Object Drawing.Font('Consolas',9);$script:gpuOutput.Location='20,125';$script:gpuOutput.Size='820,440';$script:gpuOutput.Anchor='Top,Bottom,Left,Right';$gpuTab.Controls.Add($script:gpuOutput)
RefreshGraphicsCompatibility
$deviceTab=Tab 'Driver & Device'
$deviceIntro=New-Object Windows.Forms.Label
$deviceIntro.Text='Read-only Plug-and-Play inventory: inspect device status, driver provider/version/date, INF and signature when Windows reports them. No driver changes are made.'
$deviceIntro.Location='20,12';$deviceIntro.Size='820,42';$deviceTab.Controls.Add($deviceIntro)
$deviceScan=Btn $deviceTab 'Scan devices and drivers' 20 60 230
$deviceScan.Add_Click({RefreshDeviceDriverReport})
$deviceManager=Btn $deviceTab 'Open Device Manager' 270 60 210
$deviceManager.Add_Click({OpenDeviceManager})
$deviceUpdate=Btn $deviceTab 'Windows Update' 500 60 190
$deviceUpdate.Add_Click({OpenMaintenancePage 'ms-settings:windowsupdate' 'Windows Update'})
$script:deviceStatus=New-Object Windows.Forms.Label
$script:deviceStatus.Text='Not scanned yet'
$script:deviceStatus.Location='20,108';$script:deviceStatus.Size='820,42';$deviceTab.Controls.Add($script:deviceStatus)
$script:deviceOutput=New-Object Windows.Forms.TextBox
$script:deviceOutput.Multiline=$true;$script:deviceOutput.ReadOnly=$true;$script:deviceOutput.ScrollBars='Vertical'
$script:deviceOutput.Font=New-Object Drawing.Font('Consolas',9)
$script:deviceOutput.Location='20,155';$script:deviceOutput.Size='820,390'
$script:deviceOutput.Anchor='Top,Bottom,Left,Right';$deviceTab.Controls.Add($script:deviceOutput)
RefreshDeviceDriverReport
$diagnostics=Tab 'Diagnose'
$db=Btn $diagnostics 'Run diagnostics' 20 20;$db.Add_Click({Diagnose})
$eb=Btn $diagnostics 'Export JSON' 215 20 180;$eb.Add_Click({ExportReport})
$bench=Btn $diagnostics 'Run quick benchmark' 410 20 190;$bench.Add_Click({RunBenchmark})
$baseline=Btn $diagnostics 'Save baseline' 615 20 180;$baseline.Add_Click({SaveBenchmarkBaseline})
$script:benchmarkOutput=New-Object Windows.Forms.TextBox;$script:benchmarkOutput.Multiline=$true;$script:benchmarkOutput.ReadOnly=$true;$script:benchmarkOutput.ScrollBars='Vertical';$script:benchmarkOutput.Font=New-Object Drawing.Font('Consolas',9);$script:benchmarkOutput.Location='20,75';$script:benchmarkOutput.Size='820,470';$script:benchmarkOutput.Anchor='Top,Bottom,Left,Right';$diagnostics.Controls.Add($script:benchmarkOutput)
$script:logBox=New-Object Windows.Forms.TextBox;$script:logBox.Multiline=$true;$script:logBox.ReadOnly=$true;$script:logBox.ScrollBars='Vertical';$script:logBox.Location='20,585';$script:logBox.Size='880,65';$script:logBox.Anchor='Bottom,Left,Right';$f.Controls.Add($script:logBox)
$scan.Add_Click({Diagnose});$full.Add_Click({Optimize});$export.Add_Click({ExportReport})
$f.Add_FormClosing({if($script:gameMonitor){$script:gameMonitor.Stop()};if($script:liveMonitorTimer){$script:liveMonitorTimer.Stop()};if($script:gamingSessionActive){RestoreGamingSession $true};RestoreGamePriorities})
Log 'Started. No system settings changed on launch.';RefreshBackupList;RefreshStartupList;RefreshTaskList;try{RefreshPowerPlans}catch{Log "Power plan inventory unavailable: $($_.Exception.Message)"};Diagnose;[void](ScanPrivacyFeatures);$script:loadingPrivacyToggles=$true;SyncPrivacyToggles;$script:loadingPrivacyToggles=$false
[void]$f.ShowDialog()
)
    if(-not ($allowedUserPath -or $allowedMachinePath)){throw 'This backup is outside the approved registry areas. Restore was blocked.'}
    if($allowedMachinePath -and -not (Test-IsAdministrator)){throw 'Administrator permission is required to restore this machine-wide setting. Run the app as administrator and retry.'}
    $description="Restore [$($data.Name)] in $($data.Path)?"
    if($data.ValueExisted){$description += [Environment]::NewLine + "Previous value: $($data.Value) ($($data.Kind))"}
    else{$description += [Environment]::NewLine + 'The value did not exist before optimization and will be removed.'}
    $answer=[Windows.Forms.MessageBox]::Show($description + [Environment]::NewLine + [Environment]::NewLine + 'This restores only the selected entry.','Confirm restore',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning)
    if($answer -ne [Windows.Forms.DialogResult]::Yes){return}
    if([bool]$data.ValueExisted){
      if(-not (Test-Path -LiteralPath $data.Path)){New-Item -Path $data.Path -Force | Out-Null}
      $kind=[string]$data.Kind
      if($kind -notin @('String','ExpandString','Binary','DWord','MultiString','QWord')){
        throw "Unsupported saved registry type: $kind"
      }
      if(Test-Path -LiteralPath $data.Path){
        Remove-ItemProperty -LiteralPath $data.Path -Name $data.Name -ErrorAction SilentlyContinue
      }
      $restoreValue=$data.Value
      if($kind -eq 'Binary'){$restoreValue=[byte[]]$data.Value}
      if($kind -eq 'MultiString'){$restoreValue=[string[]]$data.Value}
      New-ItemProperty -LiteralPath $data.Path -Name $data.Name -PropertyType $kind -Value $restoreValue -Force | Out-Null
    }else{
      if(Test-Path -LiteralPath $data.Path){
        Remove-ItemProperty -LiteralPath $data.Path -Name $data.Name -ErrorAction SilentlyContinue
        if(-not [bool]$data.KeyExisted){
          $key=Get-Item -LiteralPath $data.Path
          if($key.GetValueNames().Count -eq 0 -and $key.GetSubKeyNames().Count -eq 0){
            Remove-Item -LiteralPath $data.Path -Force
          }
        }
      }
    }
    Log "Restored $($data.Path) [$($data.Name)] from $([IO.Path]::GetFileName($selected.Path))."
    [Windows.Forms.MessageBox]::Show('Selected setting restored. A sign-out or restart may be needed.','Restore complete')|Out-Null
    RefreshBackupList
  }catch{
    Log "Restore failed: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show("Restore failed:" + [Environment]::NewLine + $_.Exception.Message,'Restore error',[Windows.Forms.MessageBoxButtons]::OK,[Windows.Forms.MessageBoxIcon]::Error)|Out-Null
  }
}


function GetProcessSafetyClass([string]$name,[string]$path,[int]$processId,[int]$sessionId) {
  $n=$name.ToLowerInvariant();$p=([string]$path).ToLowerInvariant()
  if($processId -le 4 -or $n -in @('system','registry','secure system','memory compression','idle')){return [pscustomobject]@{Class='Protected system';Guidance='Do not close';CanClose=$false}}
  if($p -match '\\windows\\(system32|syswow64|winsxs)\\' -or $n -in @('csrss','wininit','winlogon','services','lsass','smss','svchost','dwm','fontdrvhost','sihost','explorer','audiodg','spoolsv')){return [pscustomobject]@{Class='Windows component';Guidance='Keep running; do not terminate';CanClose=$false}}
  if($sessionId -eq 0){return [pscustomobject]@{Class='Background / service session';Guidance='Do not close from this tool; identify its owner first';CanClose=$false}}
  if($p -match '\\program files( \(x86\))?\\|\\users\\'){return [pscustomobject]@{Class='User application';Guidance='Close normally from the application when you recognize it';CanClose=$true}}
  return [pscustomobject]@{Class='Unverified process';Guidance='Identify publisher and purpose before closing';CanClose=$false}
}
function GetProcessResourceSnapshot {
  $items=New-Object System.Collections.Generic.List[object]
  foreach($proc in @(Get-Process -ErrorAction SilentlyContinue)){
    try{
      $path='';$company='';$product='';$fileVersion=''
      try{$path=$proc.Path;if($path -and (Test-Path -LiteralPath $path -PathType Leaf)){$vi=(Get-Item -LiteralPath $path -ErrorAction Stop).VersionInfo;$company=[string]$vi.CompanyName;$product=[string]$vi.ProductName;$fileVersion=[string]$vi.FileVersion}}catch{}
      $cpuSeconds=$null;try{if($proc.CPU -ge 0){$cpuSeconds=[Math]::Round([double]$proc.CPU,1)}}catch{}
      $workingSetMB=[Math]::Round($proc.WorkingSet64/1MB,1)
      $privateMB=$null;try{$privateMB=[Math]::Round($proc.PrivateMemorySize64/1MB,1)}catch{}
      $classification=GetProcessSafetyClass -name $proc.ProcessName -path $path -processId $proc.Id -sessionId $proc.SessionId
      $items.Add([pscustomobject]@{Name=$proc.ProcessName;PID=$proc.Id;SessionId=$proc.SessionId;WorkingSetMB=$workingSetMB;PrivateMemoryMB=$privateMB;TotalCpuSeconds=$cpuSeconds;Threads=$proc.Threads.Count;Handles=$proc.HandleCount;Company=$company;Product=$product;Version=$fileVersion;Path=$path;Class=$classification.Class;Guidance=$classification.Guidance;CanCloseNormally=$classification.CanClose})
    }catch{}
  }
  return @($items.ToArray()|Sort-Object WorkingSetMB -Descending)
}
function ShowProcessResourceAnalyzer {
  $dialog=New-Object Windows.Forms.Form;$dialog.Text='Background process analyzer — read-only'
  $dialog.Size=New-Object Drawing.Size(1040,650);$dialog.StartPosition='CenterParent'
  $dialog.BackColor=[Drawing.Color]::FromArgb(29,35,45);$dialog.ForeColor=[Drawing.Color]::Gainsboro
  $intro=New-Object Windows.Forms.Label
  $intro.Text='Sorted by working-set RAM. CPU seconds are lifetime totals, not live CPU percentage. Protected Windows/service processes are never offered for termination.'
  $intro.Location='15,12';$intro.Size='990,40';$dialog.Controls.Add($intro)
  $refresh=New-Object Windows.Forms.Button;$refresh.Text='Refresh process list';$refresh.Location='15,58';$refresh.Size='180,32';$dialog.Controls.Add($refresh)
  $list=New-Object Windows.Forms.ListView;$list.Location='15,100';$list.Size='990,430';$list.View='Details';$list.FullRowSelect=$true;$list.GridLines=$true;$list.Anchor='Top,Bottom,Left,Right'
  foreach($col in @(@('Process',125),@('PID',60),@('RAM MB',80),@('Private MB',85),@('CPU sec total',95),@('Threads',65),@('Class',145),@('Guidance',300))){[void]$list.Columns.Add($col[0],[int]$col[1])}
  $dialog.Controls.Add($list)
  $detail=New-Object Windows.Forms.TextBox;$detail.Location='15,540';$detail.Size='990,45';$detail.Multiline=$true;$detail.ReadOnly=$true;$detail.ScrollBars='Vertical';$detail.Anchor='Bottom,Left,Right';$dialog.Controls.Add($detail)
  $close=New-Object Windows.Forms.Button;$close.Text='Close';$close.Location='870,590';$close.Size='135,32';$close.Anchor='Bottom,Right';$dialog.Controls.Add($close)
  $load={
    $list.BeginUpdate();$list.Items.Clear()
    foreach($item in @(GetProcessResourceSnapshot)){
      $cpu=if($null -ne $item.TotalCpuSeconds){[string]$item.TotalCpuSeconds}else{'N/A'}
      $priv=if($null -ne $item.PrivateMemoryMB){[string]$item.PrivateMemoryMB}else{'N/A'}
      $row=New-Object Windows.Forms.ListViewItem([string]$item.Name)
      foreach($v in @([string]$item.PID,[string]$item.WorkingSetMB,$priv,$cpu,[string]$item.Threads,[string]$item.Class,[string]$item.Guidance)){[void]$row.SubItems.Add($v)}
      $row.Tag=$item
      if(-not $item.CanCloseNormally){$row.ForeColor=[Drawing.Color]::DarkGray}
      [void]$list.Items.Add($row)
    }
    $list.EndUpdate()
  }
  $refresh.Add_Click($load)
  $list.Add_SelectedIndexChanged({if($list.SelectedItems.Count -gt 0){$v=$list.SelectedItems[0].Tag;$nl=[Environment]::NewLine;$detail.Text=('Publisher: '+$v.Company+' | Product: '+$v.Product+' | Version: '+$v.Version+$nl+'Path: '+$v.Path+$nl+'Session: '+$v.SessionId+' | Handles: '+$v.Handles+' | Private memory: '+$v.PrivateMemoryMB+' MB')}})
  $close.Add_Click({$dialog.Close()});&$load;[void]$dialog.ShowDialog($f)
}

function GetStartupEntries {
  $items=New-Object System.Collections.Generic.List[object]
  $userRun='HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
  $machineRun='HKLM:\Software\Microsoft\Windows\CurrentVersion\Run'
  foreach($path in @($userRun,$machineRun)){
    if(Test-Path -LiteralPath $path){
      $key=Get-Item -LiteralPath $path
      foreach($name in $key.GetValueNames()){
        try{
          $kind=$key.GetValueKind($name).ToString()
          $value=$key.GetValue($name,$null,'DoNotExpandEnvironmentNames')
          $scope=if($path -eq $userRun){'Current user - manageable'}else{'All users - view only'}
          $items.Add([pscustomobject]@{Name=$name;Command=[string]$value;Path=$path;Kind=$kind;Scope=$scope;CanManage=($path -eq $userRun)})
        }catch{Log "Could not inspect startup value $name : $($_.Exception.Message)"}
      }
    }
  }
  foreach($folder in @([Environment]::GetFolderPath('Startup'),[Environment]::GetFolderPath('CommonStartup'))){
    if(Test-Path -LiteralPath $folder){
      foreach($file in (Get-ChildItem -LiteralPath $folder -File -ErrorAction SilentlyContinue)){
        $scope=if($folder -eq [Environment]::GetFolderPath('Startup')){'Current user startup folder - view only'}else{'All users startup folder - view only'}
        $items.Add([pscustomobject]@{Name=$file.Name;Command=$file.FullName;Path=$folder;Kind='File';Scope=$scope;CanManage=$false})
      }
    }
  }
  return $items
}
function GetStartupImpactAnalysis {
  $entries=@(GetStartupEntries)
  $results=New-Object System.Collections.Generic.List[object]
  foreach($entry in $entries){
    $raw=[string]$entry.Command;$expanded=[Environment]::ExpandEnvironmentVariables($raw);$exe=$null
    if($expanded -match '^\s*"([^"]+\.exe)"'){$exe=$matches[1]}
    elseif($expanded -match '^\s*(.+?\.exe)(?:\s|$)'){$exe=$matches[1].Trim('"')}
    elseif($entry.Kind -eq 'File'){$exe=$expanded}
    $exists=$false;$publisher='Not identified';$product='';$version='';$signature='Not checked';$category='Unknown';$risk='Review manually'
    if($exe -and (Test-Path -LiteralPath $exe -PathType Leaf)){
      $exists=$true
      try{$file=Get-Item -LiteralPath $exe -ErrorAction Stop;$product=[string]$file.VersionInfo.ProductName;$version=[string]$file.VersionInfo.FileVersion;$publisher=[string]$file.VersionInfo.CompanyName
        $sig=Get-AuthenticodeSignature -FilePath $exe -ErrorAction SilentlyContinue
        if($sig){$signature=[string]$sig.Status;if($sig.SignerCertificate -and $sig.SignerCertificate.Subject){$publisher=$sig.SignerCertificate.Subject}}
      }catch{}
    }elseif($exe){$category='Missing target';$risk='Check stale path before deciding'}
    $identity=($entry.Name+' '+$raw+' '+$product+' '+$publisher)
    if($identity -match '(?i)defender|securityhealth|antimalware|windows security'){$category='Windows security';$risk='Keep enabled'}
    elseif($identity -match '(?i)intel|graphics|igfx|audio|realtek|touchpad|synaptics|hotkey|oem|firmware'){$category='Hardware / driver utility';$risk='Usually keep; verify device dependency'}
    elseif($identity -match '(?i)onedrive|cloud|sync|backup'){$category='Sync / backup';$risk='Keep if you rely on automatic sync or backup'}
    elseif($identity -match '(?i)update|updater|scheduler|helper'){$category='Updater / helper';$risk='Review update and maintenance purpose'}
    elseif($identity -match '(?i)teams|discord|steam|epic|spotify|adobe|zoom|skype|launcher'){$category='User application';$risk='Optional if you do not need it at sign-in'}
    if(-not $exists -and $exe){$risk='Stale or unavailable target; investigate before changing'}
    if(-not $exe){$risk='Command format not resolved; review manually'}
    $results.Add([pscustomobject]@{Name=$entry.Name;Scope=$entry.Scope;Command=$raw;Executable=$exe;TargetExists=$exists;Publisher=$publisher;Product=$product;Version=$version;Signature=$signature;Category=$category;Guidance=$risk;CanManage=$entry.CanManage})
  }
  return @($results.ToArray())
}
function ShowStartupImpactAnalyzer {
  $dialog=New-Object Windows.Forms.Form;$dialog.Text='Startup impact analyzer — read-only review'
  $dialog.Size=New-Object Drawing.Size(900,590);$dialog.StartPosition='CenterParent'
  $dialog.BackColor=[Drawing.Color]::FromArgb(29,35,45);$dialog.ForeColor=[Drawing.Color]::Gainsboro
  $intro=New-Object Windows.Forms.Label
  $intro.Text='Inspects startup targets, file metadata, publisher/signature where available, and likely purpose. Does not measure boot-time delay or per-app resource impact.'
  $intro.Location='15,12';$intro.Size='850,42';$dialog.Controls.Add($intro)
  $list=New-Object Windows.Forms.ListView;$list.Location='15,62';$list.Size='850,410'
  $list.View='Details';$list.FullRowSelect=$true;$list.GridLines=$true;$list.Anchor='Top,Bottom,Left,Right'
  foreach($col in @(@('Name',115),@('Scope',125),@('Category',115),@('Publisher',145),@('Target',120),@('Guidance',205))){[void]$list.Columns.Add($col[0],[int]$col[1])}
  $dialog.Controls.Add($list)
  $detail=New-Object Windows.Forms.TextBox;$detail.Location='15,480';$detail.Size='850,45';$detail.Multiline=$true;$detail.ReadOnly=$true;$detail.ScrollBars='Vertical';$detail.Anchor='Bottom,Left,Right';$dialog.Controls.Add($detail)
  $close=New-Object Windows.Forms.Button;$close.Text='Close';$close.Location='730,530';$close.Size='135,32';$close.Anchor='Bottom,Right';$dialog.Controls.Add($close)
  foreach($item in @(GetStartupImpactAnalysis)){
    $target=if($item.TargetExists){'Found'}elseif($item.Executable){'Missing'}else{'Unknown'}
    $row=New-Object Windows.Forms.ListViewItem([string]$item.Name)
    [void]$row.SubItems.Add([string]$item.Scope);[void]$row.SubItems.Add([string]$item.Category);[void]$row.SubItems.Add([string]$item.Publisher);[void]$row.SubItems.Add($target);[void]$row.SubItems.Add([string]$item.Guidance)
    $row.Tag=$item;[void]$list.Items.Add($row)
  }
  $list.Add_SelectedIndexChanged({if($list.SelectedItems.Count -gt 0){$v=$list.SelectedItems[0].Tag;$nl=[Environment]::NewLine;$detail.Text=('Command: '+$v.Command+$nl+'Executable: '+$v.Executable+' | Version: '+$v.Version+' | Signature: '+$v.Signature+' | Manageable: '+$v.CanManage)}})
  $close.Add_Click({$dialog.Close()});[void]$dialog.ShowDialog($f)
}

function RefreshStartupList {
  if(-not $script:startupList){return}
  $script:startupList.Items.Clear()
  $script:startupEntries=@(GetStartupEntries)
  foreach($entry in $script:startupEntries){
    $label="[{0}] {1} — {2}" -f $entry.Scope,$entry.Name,$entry.Command
    [void]$script:startupList.Items.Add($label)
  }
  $script:disabledStartupList.Items.Clear()
  $files=Get-ChildItem -LiteralPath $script:DisabledStartup -Filter '*.json' -File -ErrorAction SilentlyContinue
  foreach($file in $files){
    try{$data=Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json;[void]$script:disabledStartupList.Items.Add([pscustomobject]@{Label=$data.Name;Path=$file.FullName})}catch{}
  }
  $script:disabledStartupList.DisplayMember='Label'
}
function DisableSelectedStartup {
  $index=$script:startupList.SelectedIndex
  if($index -lt 0 -or $index -ge $script:startupEntries.Count){return}
  $entry=$script:startupEntries[$index]
  if(-not $entry.CanManage){[Windows.Forms.MessageBox]::Show('This entry is machine-wide or in a startup folder. It is listed for visibility but is not changed by this tool.','View only')|Out-Null;return}
  $message="Disable this per-user startup entry?" + [Environment]::NewLine + [Environment]::NewLine + $entry.Name + [Environment]::NewLine + $entry.Command + [Environment]::NewLine + [Environment]::NewLine + 'A restorable backup will be saved first.'
  $answer=[Windows.Forms.MessageBox]::Show($message,'Disable startup item',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning)
  if($answer -ne [Windows.Forms.DialogResult]::Yes){return}
  try{
    $file=Join-Path $script:DisabledStartup ("startup-{0}.json" -f [guid]::NewGuid().ToString())
    [pscustomobject]@{Name=$entry.Name;Path=$entry.Path;Value=$entry.Command;Kind=$entry.Kind;DisabledAt=(Get-Date).ToString('o')} | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $file -Encoding UTF8
    Remove-ItemProperty -LiteralPath $entry.Path -Name $entry.Name -ErrorAction Stop
    Log "Disabled per-user startup entry '$($entry.Name)'; recovery=$file"
    RefreshStartupList
  }catch{
    Log "Startup disable failed: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Startup change failed')|Out-Null
  }
}
function EnableSelectedStartup {
  $selected=$script:disabledStartupList.SelectedItem
  if(-not $selected){return}
  try{
    $data=Get-Content -LiteralPath $selected.Path -Raw | ConvertFrom-Json
    if([string]$data.Path -ne 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'){throw 'The saved entry is not an approved per-user startup setting.'}
    $answer=[Windows.Forms.MessageBox]::Show("Re-enable '$($data.Name)' at sign-in?",'Enable startup item',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question)
    if($answer -ne [Windows.Forms.DialogResult]::Yes){return}
    if(-not (Test-Path -LiteralPath $data.Path)){New-Item -Path $data.Path -Force|Out-Null}
    elseif((Get-Item -LiteralPath $data.Path).GetValueNames() -contains [string]$data.Name){throw 'A startup entry with this name already exists. It was left unchanged to avoid overwriting it.'}
    $kind=[string]$data.Kind
    if($kind -notin @('String','ExpandString')){throw "Unsupported startup value type: $kind"}
    New-ItemProperty -LiteralPath $data.Path -Name ([string]$data.Name) -PropertyType $kind -Value ([string]$data.Value) -Force|Out-Null
    Remove-Item -LiteralPath $selected.Path -Force
    Log "Re-enabled per-user startup entry '$($data.Name)'."
    RefreshStartupList
  }catch{
    Log "Startup restore failed: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Startup restore failed')|Out-Null
  }
}

function GetScheduledTaskEntries {
  $items=New-Object System.Collections.Generic.List[object]
  try{$tasks=Get-ScheduledTask -ErrorAction Stop}catch{Log "Scheduled Tasks module unavailable: $($_.Exception.Message)";return $items}
  foreach($task in $tasks){
    $path=[string]$task.TaskPath
    $author=[string]$task.Author
    $isMicrosoft=($path -like '\Microsoft\*') -or ($author -match 'Microsoft')
    $enabled=[bool]$task.Settings.Enabled
    $scope=if($isMicrosoft){'Microsoft - view only'}else{'Third-party/custom task'}
    $items.Add([pscustomobject]@{Name=[string]$task.TaskName;Path=$path;Author=$author;Enabled=$enabled;Scope=$scope;CanManage=(-not $isMicrosoft)})
  }
  return $items
}
function RefreshTaskList {
  if(-not $script:taskList){return}
  $script:taskList.Items.Clear()
  $script:taskEntries=@(GetScheduledTaskEntries)
  foreach($entry in $script:taskEntries){
    $state=if($entry.Enabled){'Enabled'}else{'Disabled'}
    $label="[{0} | {1}] {2}{3}" -f $entry.Scope,$state,$entry.Path,$entry.Name
    [void]$script:taskList.Items.Add($label)
  }
  $script:taskRecoveryList.Items.Clear()
  $files=Get-ChildItem -LiteralPath $script:TaskRecovery -Filter '*.json' -File -ErrorAction SilentlyContinue
  foreach($file in $files){
    try{$data=Get-Content -LiteralPath $file.FullName -Raw|ConvertFrom-Json;[void]$script:taskRecoveryList.Items.Add([pscustomobject]@{Label=("$($data.TaskPath)$($data.TaskName) (restore prior state)");Path=$file.FullName})}catch{}
  }
  $script:taskRecoveryList.DisplayMember='Label'
}
function DisableSelectedTask {
  $index=$script:taskList.SelectedIndex
  if($index -lt 0 -or $index -ge $script:taskEntries.Count){return}
  $entry=$script:taskEntries[$index]
  if(-not $entry.CanManage){[Windows.Forms.MessageBox]::Show('Microsoft-authored or Microsoft-path tasks are view-only.','Protected task')|Out-Null;return}
  if(-not $entry.Enabled){[Windows.Forms.MessageBox]::Show('This task is already disabled.','No change needed')|Out-Null;return}
  $message="Disable this third-party/custom scheduled task?" + [Environment]::NewLine + [Environment]::NewLine + $entry.Path + $entry.Name + [Environment]::NewLine + "Author: " + $entry.Author + [Environment]::NewLine + [Environment]::NewLine + 'A recovery record will be saved first. This may stop an application from updating or running maintenance.'
  $answer=[Windows.Forms.MessageBox]::Show($message,'Disable scheduled task',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning)
  if($answer -ne [Windows.Forms.DialogResult]::Yes){return}
  try{
    $file=Join-Path $script:TaskRecovery ("task-{0}.json" -f [guid]::NewGuid().ToString())
    [pscustomobject]@{TaskName=$entry.Name;TaskPath=$entry.Path;Author=$entry.Author;WasEnabled=$entry.Enabled;RecordedAt=(Get-Date).ToString('o')} | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $file -Encoding UTF8
    Disable-ScheduledTask -TaskName $entry.Name -TaskPath $entry.Path -ErrorAction Stop|Out-Null
    Log "Disabled scheduled task $($entry.Path)$($entry.Name); recovery=$file"
    RefreshTaskList
  }catch{
    Log "Scheduled task disable failed: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Task change failed')|Out-Null
  }
}
function RestoreSelectedTask {
  $selected=$script:taskRecoveryList.SelectedItem
  if(-not $selected){return}
  try{
    $data=Get-Content -LiteralPath $selected.Path -Raw|ConvertFrom-Json
    if([bool]$data.WasEnabled -ne $true){throw 'This recovery record does not authorize enabling the task.'}
    if(([string]$data.TaskPath -like '\Microsoft\*') -or ([string]$data.Author -match 'Microsoft')){throw 'Microsoft-authored or Microsoft-path tasks are protected and cannot be restored through this manager.'}
    $message="Restore the task to its previous enabled state?" + [Environment]::NewLine + [Environment]::NewLine + [string]$data.TaskPath + [string]$data.TaskName
    $answer=[Windows.Forms.MessageBox]::Show($message,'Restore scheduled task',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question)
    if($answer -ne [Windows.Forms.DialogResult]::Yes){return}
    $task=Get-ScheduledTask -TaskName ([string]$data.TaskName) -TaskPath ([string]$data.TaskPath) -ErrorAction Stop
    if(-not $task){throw 'The original task no longer exists. It was not recreated.'}
    Enable-ScheduledTask -TaskName ([string]$data.TaskName) -TaskPath ([string]$data.TaskPath) -ErrorAction Stop|Out-Null
    Remove-Item -LiteralPath $selected.Path -Force
    Log "Restored scheduled task $($data.TaskPath)$($data.TaskName) to enabled state."
    RefreshTaskList
  }catch{
    Log "Scheduled task restore failed: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Task restore failed')|Out-Null
  }
}

function GetRegistrySettingStatus([string]$path,[string]$name) {
  try {
    if(-not (Test-Path -LiteralPath $path)){return 'Not configured'}
    $key=Get-Item -LiteralPath $path
    if($key.GetValueNames() -notcontains $name){return 'Not configured'}
    return [string]$key.GetValue($name)
  } catch { return 'Could not inspect' }
}
function ScanPrivacyFeatures {
  $items=New-Object System.Collections.Generic.List[object]
  $os=Get-CimInstance Win32_OperatingSystem
  $build=[int]$os.BuildNumber
  $items.Add([pscustomobject]@{Feature='Windows build';Status="$($os.Caption) | build $build";Detail='Read-only OS identification.'})
  $items.Add([pscustomobject]@{Feature='Advertising ID';Status=(GetRegistrySettingStatus 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled');Detail='Per-user preference. 0 usually means disabled; not configured means Windows default may apply.'})
  $items.Add([pscustomobject]@{Feature='Tailored experiences';Status=(GetRegistrySettingStatus 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy' 'TailoredExperiencesWithDiagnosticDataEnabled');Detail='Per-user preference. 0 usually means disabled; not configured means Windows default may apply.'})
  $items.Add([pscustomobject]@{Feature='Consumer content suggestions';Status=(GetRegistrySettingStatus 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SubscribedContent-338389Enabled');Detail='One content-suggestion preference only; this is not a complete telemetry switch.'})
  $items.Add([pscustomobject]@{Feature='Windows tips';Status=(GetRegistrySettingStatus 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SoftLandingEnabled');Detail='Per-user Windows tips and suggestion experience preference; availability varies by Windows build.'})
  $items.Add([pscustomobject]@{Feature='Suggested app installs';Status=(GetRegistrySettingStatus 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SilentInstalledAppsEnabled');Detail='Per-user preference related to silently installing suggested apps; does not uninstall existing apps.'})
  $items.Add([pscustomobject]@{Feature='Settings suggestions';Status=(GetRegistrySettingStatus 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'SystemPaneSuggestionsEnabled');Detail='Per-user Settings suggestions preference; exact surfaces vary by Windows version.'})
  $copilot='Package not detected'
  try {
    $pkg=Get-AppxPackage -Name '*Copilot*' -ErrorAction SilentlyContinue | Select-Object -First 1
    if($pkg){$copilot="Package detected: $($pkg.Name)"} 
  } catch {$copilot='Package query unavailable'}
  $items.Add([pscustomobject]@{Feature='Copilot app';Status=$copilot;Detail='Presence check only. Does not establish whether Copilot is enabled, signed in, or running.'})
  $widgets='Package not detected'
  try {
    $pkg=Get-AppxPackage -Name 'MicrosoftWindows.Client.WebExperience' -ErrorAction SilentlyContinue | Select-Object -First 1
    if($pkg){$widgets="Package detected: $($pkg.Name)"} 
  } catch {$widgets='Package query unavailable'}
  $items.Add([pscustomobject]@{Feature='Windows Web Experience / Widgets';Status=$widgets;Detail='Package presence check only; no package removal or task disabling.'})
  $npu='No NPU device name detected'
  try {
    $device=Get-CimInstance Win32_PnPEntity -ErrorAction Stop | Where-Object {$_.Name -match 'Neural Processing|NPU|AI Accelerator'} | Select-Object -First 1
    if($device){$npu="Possible NPU: $($device.Name)"}
  } catch {$npu='Device query unavailable'}
  $items.Add([pscustomobject]@{Feature='NPU / Recall hardware prerequisite';Status=$npu;Detail='Name-based hardware hint only. This does not determine Recall eligibility or feature state.'})
  $items.Add([pscustomobject]@{Feature='Recall';Status='Not changed or conclusively assessed';Detail='Eligibility depends on supported hardware, Windows edition/build, region, and rollout. This scan deliberately avoids guessing from a registry key.'})
  $script:privacyReport=$items
  if($script:featureList){
    $script:featureList.Items.Clear()
    foreach($item in $items){
      $line="{0}  |  {1}" -f $item.Feature,$item.Status
      $script:featureList.Items.Add($line) | Out-Null
    }
  }
  Log "Read-only privacy and optional-feature scan completed (Windows build $build). No settings changed."
  return $items
}


function ApplyPrivacyToggle([string]$feature,[bool]$enabled) {
  $settings=@{
    'Advertising ID'=@{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo';Name='Enabled';Value=0}
    'Tailored experiences'=@{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy';Name='TailoredExperiencesWithDiagnosticDataEnabled';Value=0}
    'Content suggestions'=@{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager';Name='SubscribedContent-338389Enabled';Value=0}
    'Windows tips'=@{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager';Name='SoftLandingEnabled';Value=0}
    'Suggested app installs'=@{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager';Name='SilentInstalledAppsEnabled';Value=0}
    'Settings suggestions'=@{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced';Name='SystemPaneSuggestionsEnabled';Value=0}
    'Widgets icon'=@{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced';Name='TaskbarDa';Value=0}
    'Copilot policy'=@{Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot';Name='TurnOffWindowsCopilot';Value=1}
  }
  if(-not $settings.ContainsKey($feature)){throw "Unknown privacy setting: $feature"}
  $item=$settings[$feature]
  $value=if($enabled){[int]$item.Value}else{[int](1-$item.Value)}
  $description=switch($feature){
    'Advertising ID' {if($enabled){'Disable per-user advertising ID'}else{'Allow per-user advertising ID preference'}}
    'Tailored experiences' {if($enabled){'Disable tailored experiences preference'}else{'Allow tailored experiences preference'}}
    'Content suggestions' {if($enabled){'Disable selected consumer content suggestions'}else{'Allow selected consumer content suggestions'}}
    'Windows tips' {if($enabled){'Disable the per-user Windows tips preference'}else{'Allow the per-user Windows tips preference'}}
    'Suggested app installs' {if($enabled){'Disable the per-user suggested app installation preference'}else{'Allow the per-user suggested app installation preference'}}
    'Settings suggestions' {if($enabled){'Disable per-user Settings suggestions'}else{'Allow per-user Settings suggestions'}}
    'Widgets icon' {if($enabled){'Hide Widgets taskbar icon'}else{'Show Widgets taskbar icon'}}
    'Copilot policy' {if($enabled){'Set per-user policy to turn off Windows Copilot where supported'}else{'Remove this per-user Copilot policy override'}}
  }
  $answer=[Windows.Forms.MessageBox]::Show($description + [Environment]::NewLine + [Environment]::NewLine + 'A backup will be saved before changing the registry. Continue?',$feature,[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question)
  if($answer -ne [Windows.Forms.DialogResult]::Yes){return $false}
  if($feature -eq 'Copilot policy' -and -not $enabled){
    # Restore policy absence only when no prior snapshot exists is not safe; use the regular reversible writer for the default value.
  }
  SetDwordReversible $item.Path $item.Name $value
  if($feature -eq 'Widgets icon'){
    Log 'Widgets toggle controls taskbar icon visibility only; it does not uninstall or stop the Widgets package.'
  }
  if($feature -eq 'Copilot policy'){
    Log 'Copilot policy may be ignored on some Windows editions/builds and does not uninstall the Copilot app.'
  }
  return $true
}
function SyncPrivacyToggles {
  if(-not $script:privacyToggles){return}
  $map=@{
    'Advertising ID'=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo','Enabled',0)
    'Tailored experiences'=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy','TailoredExperiencesWithDiagnosticDataEnabled',0)
    'Content suggestions'=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager','SubscribedContent-338389Enabled',0)
    'Windows tips'=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager','SoftLandingEnabled',0)
    'Suggested app installs'=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager','SilentInstalledAppsEnabled',0)
    'Settings suggestions'=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced','SystemPaneSuggestionsEnabled',0)
    'Widgets icon'=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced','TaskbarDa',0)
    'Copilot policy'=@('HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot','TurnOffWindowsCopilot',1)
  }
  foreach($feature in $map.Keys){
    $entry=$map[$feature]
    $raw=GetRegistrySettingStatus $entry[0] $entry[1]
    $control=$script:privacyToggles[$feature]
    $control.Checked=($raw -ne 'Not configured' -and [string]$raw -eq [string]$entry[2])
  }
}

function Optimize {
  $items=@(
    @{Title='Disable per-user advertising ID';Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo';Name='Enabled';Value=0},
    @{Title='Disable tailored experiences';Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy';Name='TailoredExperiencesWithDiagnosticDataEnabled';Value=0},
    @{Title='Reduce consumer content suggestions';Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager';Name='SubscribedContent-338389Enabled';Value=0},
    @{Title='Disable Windows tips preference';Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager';Name='SoftLandingEnabled';Value=0},
    @{Title='Disable suggested app installation preference';Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager';Name='SilentInstalledAppsEnabled';Value=0},
    @{Title='Disable Settings suggestions';Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced';Name='SystemPaneSuggestionsEnabled';Value=0}
  )
  $summary=($items | ForEach-Object {$_.Title}) -join [Environment]::NewLine
  $msg="The following reversible per-user settings will be changed:" + [Environment]::NewLine + $summary + [Environment]::NewLine + [Environment]::NewLine + 'This first release preserves Defender, Firewall, Windows Update, and essential services. Continue?'
  $answer=[Windows.Forms.MessageBox]::Show($msg,'Review full optimization',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question)
  if($answer -ne [Windows.Forms.DialogResult]::Yes){Log 'Optimization cancelled.';return}
  foreach($i in $items){SetDwordReversible $i.Path $i.Name $i.Value}
  SyncPrivacyToggles
  [void](ScanPrivacyFeatures)
  Log 'Initial safe optimization completed; sign-out or restart may be required.'
  RefreshBackupList
  [Windows.Forms.MessageBox]::Show('Selected settings applied. Backups and logs are in ' + $Root,'UHD 620 Overdrive') | Out-Null
}

function GetAIControlReport {
  $rows=New-Object System.Collections.Generic.List[object]
  $definitions=@(
    @{Feature='Windows Copilot (legacy policy)';Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot';Name='TurnOffWindowsCopilot';Scope='User';Detail='Legacy policy is deprecated and does not reliably control the newer Copilot app experience.'},
    @{Feature='Click to Do';Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsAI';Name='DisableClickToDo';Scope='User';Detail='Windows AI policy; availability depends on Windows 11 build and supported feature rollout.'},
    @{Feature='Recall snapshot saving';Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsAI';Name='DisableAIDataAnalysis';Scope='User';Detail='Disables saving snapshots for Recall. Applying this policy can delete snapshots already saved by Recall.'},
    @{Feature='Paint Cocreator';Path='HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\Paint';Name='DisableCocreator';Scope='Device';Detail='Device-level policy. This app reports it but does not change machine-wide policy.'},
    @{Feature='Paint Generative Fill';Path='HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\Paint';Name='DisableGenerativeFill';Scope='Device';Detail='Device-level policy. This app reports it but does not change machine-wide policy.'},
    @{Feature='Paint Image Creator';Path='HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\Paint';Name='DisableImageCreator';Scope='Device';Detail='Device-level policy. This app reports it but does not change machine-wide policy.'},
    @{Feature='Notepad AI';Path='HKLM:\Software\Policies\WindowsNotepad';Name='DisableAIFeatures';Scope='Device';Detail='Machine-wide Notepad policy; this app reports it but does not change machine-wide policy.'}
  )
  foreach($item in $definitions){
    $raw=GetRegistrySettingStatus $item.Path $item.Name
    $status=if($raw -eq 'Not configured'){'Not configured'}elseif($raw -eq 'Could not inspect'){'Could not inspect'}elseif([string]$raw -eq '1'){'Disabled by policy'}else{'Policy value: ' + [string]$raw}
    $rows.Add([pscustomobject]@{Feature=$item.Feature;Status=$status;Scope=$item.Scope;Detail=$item.Detail;Path=$item.Path;Name=$item.Name})
  }
  foreach($appName in @('*Copilot*','*Recall*')){
    try{
      $packages=@(Get-AppxPackage -Name $appName -ErrorAction Stop)
      if($packages.Count -gt 0){
        foreach($pkg in $packages){$rows.Add([pscustomobject]@{Feature='Installed package';Status='Detected: ' + $pkg.Name;Scope='Inventory';Detail='Package presence only. This does not prove the feature is active or running.';Path='';Name=''})}
      }else{$rows.Add([pscustomobject]@{Feature='Package search ' + $appName;Status='No current-user package detected';Scope='Inventory';Detail='This does not rule out machine-wide installation, web experiences, or other AI applications.';Path='';Name=''})}
    }catch{$rows.Add([pscustomobject]@{Feature='Package search ' + $appName;Status='Query unavailable';Scope='Inventory';Detail=$_.Exception.Message;Path='';Name=''})}
  }
  $script:aiControlReport=$rows
  if($script:aiReportList){
    $script:aiReportList.Items.Clear()
    foreach($row in $rows){[void]$script:aiReportList.Items.Add(('{0} | {1} | {2}' -f $row.Feature,$row.Status,$row.Scope))}
  }
  Log 'AI feature and policy inventory completed; no settings changed.'
  return $rows
}
function SyncAIToggles {
  if(-not $script:aiToggles){return}
  $map=@{
    'Windows Copilot (legacy policy)'=@('HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot','TurnOffWindowsCopilot')
    'Click to Do'=@('HKCU:\Software\Policies\Microsoft\Windows\WindowsAI','DisableClickToDo')
    'Recall snapshot saving'=@('HKCU:\Software\Policies\Microsoft\Windows\WindowsAI','DisableAIDataAnalysis')
  }
  foreach($feature in $map.Keys){
    $entry=$map[$feature]
    $raw=GetRegistrySettingStatus $entry[0] $entry[1]
    $script:aiToggles[$feature].Checked=($raw -ne 'Not configured' -and [string]$raw -eq '1')
  }
}
function ApplyAIToggle([string]$feature,[bool]$enabled) {
  $settings=@{
    'Windows Copilot (legacy policy)'=@{Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot';Name='TurnOffWindowsCopilot';Value=1}
    'Click to Do'=@{Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsAI';Name='DisableClickToDo';Value=1}
    'Recall snapshot saving'=@{Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsAI';Name='DisableAIDataAnalysis';Value=1}
  }
  if(-not $settings.ContainsKey($feature)){throw "Unknown AI control: $feature"}
  $item=$settings[$feature]
  $value=if($enabled){[int]$item.Value}else{0}
  $description=switch($feature){
    'Windows Copilot (legacy policy)' {if($enabled){'Apply the legacy per-user Windows Copilot disable policy. Microsoft marks this policy deprecated; it may not control the newer Copilot app.'}else{'Set the legacy Windows Copilot policy to its default enabled/not-configured value.'}}
    'Click to Do' {if($enabled){'Disable Click to Do through the supported per-user Windows AI policy, where available.'}else{'Set the Click to Do policy to its default enabled/not-configured value.'}}
    'Recall snapshot saving' {if($enabled){'Disable saving snapshots for Recall. IMPORTANT: Microsoft documents that applying this policy can delete snapshots already saved by Recall.'}else{'Allow the user choice for Recall snapshot saving again. This does not enable Recall by itself.'}}
  }
  $answer=[Windows.Forms.MessageBox]::Show($description + [Environment]::NewLine + [Environment]::NewLine + 'A registry backup will be saved before changing this setting. Continue?',$feature,[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning)
  if($answer -ne [Windows.Forms.DialogResult]::Yes){return $false}
  SetDwordReversible $item.Path $item.Name $value
  SyncAIToggles
  [void](GetAIControlReport)
  return $true
}

function GetGameProfiles {
  if(-not (Test-Path -LiteralPath $script:GameProfilesFile)){return @()}
  try{
    $data=Get-Content -LiteralPath $script:GameProfilesFile -Raw|ConvertFrom-Json
    if($null -eq $data){return @()}
    return @($data|Where-Object {$_.ProcessName -match '^[A-Za-z0-9_.-]+$' -and $_.PriorityClass -in @('Normal','AboveNormal')})
  }catch{Log "Game profile file could not be read: $($_.Exception.Message)";return @()}
}
function SaveGameProfiles($profiles) {
  $profiles|ConvertTo-Json -Depth 4|Set-Content -LiteralPath $script:GameProfilesFile -Encoding UTF8
}
function RefreshGameProfiles {
  if(-not $script:gameProfileList){return}
  $script:gameProfileList.Items.Clear()
  $script:gameProfiles=@(GetGameProfiles)
  foreach($profile in $script:gameProfiles){
    $resolution=if($profile.Resolution){$profile.Resolution}else{'Native / game default'}
    $preset=if($profile.GraphicsPreset){$profile.GraphicsPreset}else{'Balanced'}
    [void]$script:gameProfileList.Items.Add("$($profile.ProcessName) — $($profile.PriorityClass) — $resolution / $preset")
  }
  $script:gameProfileStatus.Text="Saved profiles: $($script:gameProfiles.Count). Profiles apply only when you press Apply."
}
function SaveGameProfile {
  $name=[IO.Path]::GetFileNameWithoutExtension($script:game.Text.Trim())
  if($name -notmatch '^[A-Za-z0-9_.-]+$'){[Windows.Forms.MessageBox]::Show('Enter a valid game process name, without .exe.','Game profile')|Out-Null;return}
  $priority=[string]$script:gamePriority.SelectedItem
  if($priority -notin @('Normal','AboveNormal')){$priority='AboveNormal'}
  $resolution=[string]$script:gameResolution.SelectedItem
  if($resolution -notin @('1280x720','1366x768','1600x900','Native / game default')){$resolution='1280x720'}
  $preset=[string]$script:gameGraphicsPreset.SelectedItem
  if($preset -notin @('Low','Balanced')){$preset='Low'}
  $profiles=@(GetGameProfiles|Where-Object {$_.ProcessName -ine $name})
  $profiles+= [pscustomobject]@{ProcessName=$name;PriorityClass=$priority;Resolution=$resolution;GraphicsPreset=$preset}
  SaveGameProfiles $profiles
  RefreshGameProfiles
  Log "Saved game profile for $name ($priority; $resolution; $preset graphics guidance)."
}
function LoadFoxholeOptimizationProfile {
  $script:game.Text='Foxhole'
  $script:gamePriority.SelectedItem='Normal'
  $script:gameResolution.SelectedItem='1280x720'
  $script:gameGraphicsPreset.SelectedItem='Low'
  SaveGameProfile
  $script:gameProfileStatus.Text='Foxhole starter profile saved. Use Detect running apps while the game is open to confirm its executable name.'
  Log 'Loaded Foxhole starter profile: 1280x720, Low graphics guidance, Normal process priority.'
}
function SelectGameProfile {
  $index=$script:gameProfileList.SelectedIndex
  if($index -lt 0 -or $index -ge $script:gameProfiles.Count){return $false}
  $profile=$script:gameProfiles[$index]
  $script:game.Text=$profile.ProcessName
  $script:gamePriority.SelectedItem=$profile.PriorityClass
  $resolution=if($profile.Resolution){[string]$profile.Resolution}else{'1280x720'}
  if($script:gameResolution.Items.Contains($resolution)){$script:gameResolution.SelectedItem=$resolution}else{$script:gameResolution.SelectedItem='1280x720'}
  $preset=if($profile.GraphicsPreset){[string]$profile.GraphicsPreset}else{'Low'}
  if($script:gameGraphicsPreset.Items.Contains($preset)){$script:gameGraphicsPreset.SelectedItem=$preset}else{$script:gameGraphicsPreset.SelectedItem='Low'}
  return $true
}
function GetVisibleGameCandidates {
  $excluded=@('explorer','searchhost','startmenuexperiencehost','shellexperiencehost','textinputhost','applicationframehost','systemsettings','taskmgr','uhd620-overdrive')
  $ownPid=$PID
  return @(Get-Process -ErrorAction SilentlyContinue|Where-Object {
    $_.Id -ne $ownPid -and $_.MainWindowHandle -ne 0 -and
    -not [string]::IsNullOrWhiteSpace($_.MainWindowTitle) -and
    $_.ProcessName -notin $excluded
  }|Sort-Object ProcessName,Id)
}
function RefreshDetectedGames {
  if(-not $script:detectedGameList){return}
  $script:detectedGameList.Items.Clear()
  $script:detectedGameCandidates=@(GetVisibleGameCandidates)
  foreach($candidate in $script:detectedGameCandidates){
    [void]$script:detectedGameList.Items.Add("$($candidate.ProcessName) (PID $($candidate.Id)) — $($candidate.MainWindowTitle)")
  }
  if($script:detectedGameStatus){$script:detectedGameStatus.Text="Found $($script:detectedGameCandidates.Count) visible application window(s). Detection is heuristic; select the correct game."}
}
function UseDetectedGame {
  $index=$script:detectedGameList.SelectedIndex
  if($index -lt 0 -or $index -ge $script:detectedGameCandidates.Count){
    [Windows.Forms.MessageBox]::Show('Select a detected application first.','Game detection')|Out-Null
    return
  }
  $candidate=$script:detectedGameCandidates[$index]
  $script:game.Text=$candidate.ProcessName
  $profileIndex=-1
  for($i=0;$i -lt $script:gameProfiles.Count;$i++){
    if($script:gameProfiles[$i].ProcessName -ieq $candidate.ProcessName){$profileIndex=$i;break}
  }
  if($profileIndex -ge 0){
    $script:gameProfileList.SelectedIndex=$profileIndex
    [void](SelectGameProfile)
    Log "Detected $($candidate.ProcessName); loaded its saved game profile."
  }else{
    Log "Detected $($candidate.ProcessName). No saved profile exists yet; choose settings and save a profile."
  }
  RefreshGameProcessStatus
  return $true
}
function ShowDetectedGamesDialog {
  $dialog=New-Object Windows.Forms.Form
  $script:detectedDialog=$dialog
  $dialog.Text='Detect running games / applications'
  $dialog.Size=New-Object Drawing.Size(760,440)
  $dialog.StartPosition='CenterParent'
  $dialog.BackColor=[Drawing.Color]::FromArgb(29,35,45)
  $dialog.ForeColor=[Drawing.Color]::Gainsboro
  $script:detectedGameList=New-Object Windows.Forms.ListBox
  $script:detectedGameList.Location='15,15'
  $script:detectedGameList.Size='710,290'
  $script:detectedGameList.Anchor='Top,Bottom,Left,Right'
  $dialog.Controls.Add($script:detectedGameList)
  $script:detectedGameStatus=New-Object Windows.Forms.Label
  $script:detectedGameStatus.Text='Detection has not been run.'
  $script:detectedGameStatus.Location='15,315'
  $script:detectedGameStatus.Size='710,35'
  $dialog.Controls.Add($script:detectedGameStatus)
  $refresh=New-Object Windows.Forms.Button
  $refresh.Text='Refresh list';$refresh.Location='15,355';$refresh.Size='150,35'
  $dialog.Controls.Add($refresh)
  $use=New-Object Windows.Forms.Button
  $use.Text='Use selected app';$use.Location='180,355';$use.Size='170,35'
  $dialog.Controls.Add($use)
  $close=New-Object Windows.Forms.Button
  $close.Text='Close';$close.Location='575,355';$close.Size='150,35'
  $dialog.Controls.Add($close)
  $refresh.Add_Click({RefreshDetectedGames})
  $use.Add_Click({if(UseDetectedGame){$script:detectedDialog.Close()}})
  $dialog.Add_Shown({RefreshDetectedGames})
  $close.Add_Click({$script:detectedDialog.Close()})
  [void]$dialog.ShowDialog($f)
}
function GetFramePacingSummary([string]$csvPath,[string]$processName,[string]$captureLabel='') {
  if(-not(Test-Path -LiteralPath $csvPath)){throw 'PresentMon did not create a CSV file. Check its console output and permissions.'}
  $rows=@(Import-Csv -LiteralPath $csvPath -ErrorAction Stop)
  if($rows.Count -eq 0){throw 'The capture contains no frame records. Confirm the game was rendering during the capture.'}
  $column=$null
  foreach($candidate in @('MsBetweenPresents','MsBetweenDisplayChange')){
    if($rows[0].PSObject.Properties.Name -contains $candidate){$column=$candidate;break}
  }
  if(-not $column){throw ('No supported frame-time column was found. CSV columns: '+($rows[0].PSObject.Properties.Name -join ', '))}
  $times=New-Object 'System.Collections.Generic.List[double]'
  foreach($row in $rows){
    $value=0.0
    if([double]::TryParse([string]$row.$column,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$value) -and $value -gt 0 -and $value -lt 1000){$times.Add($value)}
  }
  if($times.Count -lt 30){throw "Only $($times.Count) valid frame-time samples were found. Capture a longer gameplay segment."}
  $sorted=@($times|Sort-Object)
  $avg=[math]::Round((($times|Measure-Object -Average).Average),2)
  $p95Index=[math]::Min($sorted.Count-1,[math]::Max(0,[math]::Ceiling($sorted.Count*0.95)-1))
  $p99Index=[math]::Min($sorted.Count-1,[math]::Max(0,[math]::Ceiling($sorted.Count*0.99)-1))
  $p999Index=[math]::Min($sorted.Count-1,[math]::Max(0,[math]::Ceiling($sorted.Count*0.999)-1))
  $p95=[math]::Round($sorted[$p95Index],2);$p99=[math]::Round($sorted[$p99Index],2);$p999=[math]::Round($sorted[$p999Index],2)
  $fps=[math]::Round(1000/$avg,1);$low1=[math]::Round(1000/$p99,1);$low01=[math]::Round(1000/$p999,1)
  $summary=[pscustomobject]@{TimestampUtc=[DateTime]::UtcNow.ToString('o');ProcessName=$processName;CaptureLabel=$captureLabel;Frames=$times.Count;AverageFrameTimeMs=$avg;AverageFpsFromFrameTime=$fps;P95FrameTimeMs=$p95;P99FrameTimeMs=$p99;P99_9FrameTimeMs=$p999;Approx1PercentLowFps=$low1;Approx0_1PercentLowFps=$low01;FrameTimeColumn=$column;CsvPath=$csvPath}
  $history=Join-Path $env:LOCALAPPDATA 'UHD620Overdrive\frame-pacing-history.jsonl'
  $summary|ConvertTo-Json -Compress|Add-Content -LiteralPath $history -Encoding UTF8
  return $summary
}
function ShowFramePacingAnalyzer {
  $name=[IO.Path]::GetFileNameWithoutExtension($script:game.Text.Trim())
  if($name -notmatch '^[A-Za-z0-9_.-]+$'){[Windows.Forms.MessageBox]::Show('Load a game profile or enter a valid process name first.','Frame pacing analyzer')|Out-Null;return}
  $dialog=New-Object Windows.Forms.Form
  $dialog.Text='Frame pacing analyzer — '+$name;$dialog.Size=New-Object Drawing.Size(760,470);$dialog.StartPosition='CenterParent'
  $intro=New-Object Windows.Forms.Label;$intro.Text='PresentMon captures per-frame timing for 60 seconds. Keep the game running and play normally.';$intro.Location='15,12';$intro.Size='710,42';$dialog.Controls.Add($intro)
  $pathBox=New-Object Windows.Forms.TextBox;$pathBox.Location='15,75';$pathBox.Size='560,25';$pathBox.Anchor='Top,Left,Right';$dialog.Controls.Add($pathBox)
  $browse=New-Object Windows.Forms.Button;$browse.Text='Browse PresentMon...';$browse.Location='590,72';$browse.Size='135,30';$browse.Anchor='Top,Right';$dialog.Controls.Add($browse)
  $labelCaption=New-Object Windows.Forms.Label;$labelCaption.Text='Capture label (optional — e.g. 720p Low — frontline):';$labelCaption.Location='15,108';$labelCaption.Size='350,22';$dialog.Controls.Add($labelCaption)
  $labelBox=New-Object Windows.Forms.TextBox;$labelBox.Location='365,105';$labelBox.Size='360,25';$labelBox.Anchor='Top,Left,Right';$dialog.Controls.Add($labelBox)
  $output=New-Object Windows.Forms.TextBox;$output.Multiline=$true;$output.ReadOnly=$true;$output.ScrollBars='Vertical';$output.Font=New-Object Drawing.Font('Consolas',9);$output.Location='15,140';$output.Size='710,225';$output.Anchor='Top,Bottom,Left,Right';$dialog.Controls.Add($output)
  $status=New-Object Windows.Forms.Label;$status.Text='Select PresentMon.exe, then start a capture.';$status.Location='15,375';$status.Size='710,25';$status.Anchor='Bottom,Left,Right';$dialog.Controls.Add($status)
  $capture=New-Object Windows.Forms.Button;$capture.Text='Capture 60 seconds';$capture.Location='15,410';$capture.Size='180,32';$capture.Anchor='Bottom,Left';$dialog.Controls.Add($capture)
  $close=New-Object Windows.Forms.Button;$close.Text='Close';$close.Location='605,410';$close.Size='120,32';$close.Anchor='Bottom,Right';$dialog.Controls.Add($close)
  $script:frameCaptureTimer=$null;$script:frameCaptureProcess=$null
  $browse.Add_Click({
    $picker=New-Object Windows.Forms.OpenFileDialog;$picker.Title='Select PresentMon console executable';$picker.Filter='PresentMon executable (PresentMon.exe)|PresentMon.exe|Executable files (*.exe)|*.exe'
    if($picker.ShowDialog($dialog) -eq [Windows.Forms.DialogResult]::OK){$pathBox.Text=$picker.FileName};$picker.Dispose()
  })
  $capture.Add_Click({
    $exe=$pathBox.Text.Trim()
    if(-not(Test-Path -LiteralPath $exe -PathType Leaf) -or [IO.Path]::GetFileName($exe) -ine 'PresentMon.exe'){[Windows.Forms.MessageBox]::Show('Select the official PresentMon.exe file.','Frame pacing analyzer')|Out-Null;return}
    if(@(Get-Process -Name $name -ErrorAction SilentlyContinue).Count -eq 0){[Windows.Forms.MessageBox]::Show('The selected game is not running. Start it first.','Frame pacing analyzer')|Out-Null;return}
    $folder=Join-Path $env:LOCALAPPDATA 'UHD620Overdrive\FramePacing';New-Item -ItemType Directory -Path $folder -Force|Out-Null
    $script:frameCaptureLabel=$labelBox.Text.Trim()
    $csv=Join-Path $folder ($name+'-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'.csv')
    $argsText='-process_name "'+$name+'.exe" -output_file "'+$csv+'" -timed 60 -terminate_after_timed -no_console_stats'
    try{
      $info=New-Object Diagnostics.ProcessStartInfo;$info.FileName=$exe;$info.Arguments=$argsText;$info.WorkingDirectory=(Split-Path -Parent $exe);$info.UseShellExecute=$true
      $script:frameCaptureProcess=[Diagnostics.Process]::Start($info);if(-not $script:frameCaptureProcess){throw 'PresentMon did not start.'}
      $capture.Enabled=$false;$status.Text='Capturing for 60 seconds. Return to the game and play normally.';$output.Text='Capture started: '+(Get-Date).ToString('s')
      $script:frameCaptureTimer=New-Object Windows.Forms.Timer;$script:frameCaptureTimer.Interval=1000
      $script:frameCaptureTimer.Add_Tick({
        try{
          if($script:frameCaptureProcess.HasExited){
            $script:frameCaptureTimer.Stop();$script:frameCaptureTimer.Dispose();$script:frameCaptureTimer=$null;$capture.Enabled=$true
            $summary=GetFramePacingSummary $csv $name $script:frameCaptureLabel
            $output.Text=('Label: {0}{9}Frames: {1}{9}Average frame time: {2} ms{9}Average FPS (derived): {3}{9}P95 frame time: {4} ms{9}P99 frame time: {5} ms{9}Approx. 1% low: {6} FPS{9}Approx. 0.1% low: {7} FPS{9}CSV: {8}{9}{9}Higher percentile frame times indicate longer frames and potential stutter.' -f $(if($summary.CaptureLabel){$summary.CaptureLabel}else{'(unlabelled)'}),$summary.Frames,$summary.AverageFrameTimeMs,$summary.AverageFpsFromFrameTime,$summary.P95FrameTimeMs,$summary.P99FrameTimeMs,$summary.Approx1PercentLowFps,$summary.Approx0_1PercentLowFps,$csv,[Environment]::NewLine)
            $status.Text='Capture complete. Summary saved to local history.';Log ('Frame pacing capture completed for '+$name+' ('+$summary.Frames+' frames).')
          }
        }catch{$script:frameCaptureTimer.Stop();$script:frameCaptureTimer.Dispose();$script:frameCaptureTimer=$null;$capture.Enabled=$true;$status.Text='Capture analysis failed.';$output.AppendText([Environment]::NewLine+$_.Exception.Message);Log ('Frame pacing analysis failed: '+$_.Exception.Message)}
      })
      $script:frameCaptureTimer.Start()
    }catch{$capture.Enabled=$true;$status.Text='Could not start PresentMon.';$output.AppendText([Environment]::NewLine+$_.Exception.Message);Log ('PresentMon launch failed: '+$_.Exception.Message)}
  })
  $close.Add_Click({if($script:frameCaptureTimer){$script:frameCaptureTimer.Stop();$script:frameCaptureTimer.Dispose();$script:frameCaptureTimer=$null};$dialog.Close()})
  [void]$dialog.ShowDialog($f)
}
function GetFramePacingHistory {
  $path=Join-Path $env:LOCALAPPDATA 'UHD620Overdrive\frame-pacing-history.jsonl'
  $records=New-Object 'System.Collections.Generic.List[object]'
  if(-not(Test-Path -LiteralPath $path)){return @()}
  foreach($line in @(Get-Content -LiteralPath $path -ErrorAction SilentlyContinue)){
    if([string]::IsNullOrWhiteSpace($line)){continue}
    try{
      $item=$line|ConvertFrom-Json -ErrorAction Stop
      if($item.ProcessName -and $item.CsvPath -and $item.Frames -gt 0 -and $item.AverageFpsFromFrameTime -gt 0){
        $records.Add($item)
      }
    }catch{continue}
  }
  return @($records|Sort-Object TimestampUtc -Descending)
}
function ShowFramePacingComparison {
  $records=@(GetFramePacingHistory)
  if($records.Count -eq 0){
    [Windows.Forms.MessageBox]::Show('No valid frame-pacing captures were found yet. Run the Frame pacing analyzer first.','Frame pacing comparisons')|Out-Null
    return
  }
  $dialog=New-Object Windows.Forms.Form
  $dialog.Text='Frame pacing history and comparison';$dialog.Size=New-Object Drawing.Size(900,610);$dialog.StartPosition='CenterParent'
  $intro=New-Object Windows.Forms.Label
  $intro.Text='Select exactly two captures to compare. Use the same game scene, duration, power plan and in-game settings for meaningful results.'
  $intro.Location='15,12';$intro.Size='850,38';$dialog.Controls.Add($intro)
  $list=New-Object Windows.Forms.ListBox
  $list.SelectionMode='MultiExtended';$list.HorizontalScrollbar=$true
  $list.Location='15,58';$list.Size='850,210';$list.Anchor='Top,Left,Right';$dialog.Controls.Add($list)
  $script:framePacingHistoryItems=$records
  foreach($record in $records){
    $stamp=$record.TimestampUtc
    try{$stamp=([DateTime]::Parse($record.TimestampUtc).ToLocalTime()).ToString('yyyy-MM-dd HH:mm:ss')}catch{}
    $captureName=if($record.CaptureLabel){$record.CaptureLabel}else{'(unlabelled)'}
    $label='{0} | {1} | {2} | {3} FPS | P99 {4} ms | 1% low {5} | {6} frames' -f $stamp,$record.ProcessName,$captureName,$record.AverageFpsFromFrameTime,$record.P99FrameTimeMs,$record.Approx1PercentLowFps,$record.Frames
    [void]$list.Items.Add($label)
  }
  $detail=New-Object Windows.Forms.TextBox
  $detail.Multiline=$true;$detail.ReadOnly=$true;$detail.ScrollBars='Vertical';$detail.Font=New-Object Drawing.Font('Consolas',9)
  $detail.Location='15,280';$detail.Size='850,230';$detail.Anchor='Top,Bottom,Left,Right';$dialog.Controls.Add($detail)
  $compare=New-Object Windows.Forms.Button;$compare.Text='Compare selected (2)';$compare.Location='15,525';$compare.Size='175,32';$compare.Anchor='Bottom,Left';$dialog.Controls.Add($compare)
  $openCsv=New-Object Windows.Forms.Button;$openCsv.Text='Open selected CSV';$openCsv.Location='205,525';$openCsv.Size='155,32';$openCsv.Anchor='Bottom,Left';$dialog.Controls.Add($openCsv)
  $refresh=New-Object Windows.Forms.Button;$refresh.Text='Refresh history';$refresh.Location='375,525';$refresh.Size='145,32';$refresh.Anchor='Bottom,Left';$dialog.Controls.Add($refresh)
  $close=New-Object Windows.Forms.Button;$close.Text='Close';$close.Location='745,525';$close.Size='120,32';$close.Anchor='Bottom,Right';$dialog.Controls.Add($close)
  $list.Add_SelectedIndexChanged({
    if($list.SelectedIndices.Count -eq 1){
      $r=$script:framePacingHistoryItems[$list.SelectedIndices[0]]
      $detail.Text=($r|ConvertTo-Json -Depth 5)
    }
  })
  $compare.Add_Click({
    if($list.SelectedIndices.Count -ne 2){
      [Windows.Forms.MessageBox]::Show('Select exactly two capture records.','Frame pacing comparisons')|Out-Null
      return
    }
    $a=$script:framePacingHistoryItems[$list.SelectedIndices[0]]
    $b=$script:framePacingHistoryItems[$list.SelectedIndices[1]]
    $fpsDelta=[math]::Round([double]$a.AverageFpsFromFrameTime-[double]$b.AverageFpsFromFrameTime,1)
    $p99Delta=[math]::Round([double]$a.P99FrameTimeMs-[double]$b.P99FrameTimeMs,2)
    $lowDelta=[math]::Round([double]$a.Approx1PercentLowFps-[double]$b.Approx1PercentLowFps,1)
    $detail.Text=@(
      'CAPTURE A (newer/first selected)'
      ('Game: {0} | Label: {1} | Frames: {2} | Average FPS: {3} | P99: {4} ms | Approx. 1% low: {5} FPS' -f $a.ProcessName,$(if($a.CaptureLabel){$a.CaptureLabel}else{'(unlabelled)'}),$a.Frames,$a.AverageFpsFromFrameTime,$a.P99FrameTimeMs,$a.Approx1PercentLowFps)
      ('Timestamp: '+$a.TimestampUtc)
      ('CSV: '+$a.CsvPath)
      ''
      'CAPTURE B (second selected)'
      ('Game: {0} | Label: {1} | Frames: {2} | Average FPS: {3} | P99: {4} ms | Approx. 1% low: {5} FPS' -f $b.ProcessName,$(if($b.CaptureLabel){$b.CaptureLabel}else{'(unlabelled)'}),$b.Frames,$b.AverageFpsFromFrameTime,$b.P99FrameTimeMs,$b.Approx1PercentLowFps)
      ('Timestamp: '+$b.TimestampUtc)
      ('CSV: '+$b.CsvPath)
      ''
      'A minus B'
      ('Average FPS: {0} FPS' -f $fpsDelta)
      ('P99 frame time: {0} ms (negative means shorter frames in A)' -f $p99Delta)
      ('Approx. 1% low: {0} FPS' -f $lowDelta)
      ''
      'Interpretation: this is a descriptive comparison, not proof that a resolution or graphics setting caused the difference. Keep scene, duration, game state, power plan, background load and PresentMon version as consistent as possible.'
    ) -join [Environment]::NewLine
  })
  $openCsv.Add_Click({
    if($list.SelectedIndices.Count -ne 1){[Windows.Forms.MessageBox]::Show('Select one capture first.','Open capture CSV')|Out-Null;return}
    $r=$script:framePacingHistoryItems[$list.SelectedIndices[0]]
    if(Test-Path -LiteralPath $r.CsvPath -PathType Leaf){Start-Process -FilePath $r.CsvPath}
    else{[Windows.Forms.MessageBox]::Show('The original CSV is no longer at the saved path.','Open capture CSV')|Out-Null}
  })
  $refresh.Add_Click({
    $updated=@(GetFramePacingHistory)
    $script:framePacingHistoryItems=$updated;$list.Items.Clear()
    foreach($record in $updated){
      $stamp=$record.TimestampUtc
      try{$stamp=([DateTime]::Parse($record.TimestampUtc).ToLocalTime()).ToString('yyyy-MM-dd HH:mm:ss')}catch{}
      $captureName=if($record.CaptureLabel){$record.CaptureLabel}else{'(unlabelled)'}
      [void]$list.Items.Add(('{0} | {1} | {2} | {3} FPS | P99 {4} ms | 1% low {5} | {6} frames' -f $stamp,$record.ProcessName,$captureName,$record.AverageFpsFromFrameTime,$record.P99FrameTimeMs,$record.Approx1PercentLowFps,$record.Frames))
    }
    $detail.Clear()
  })
  $close.Add_Click({$dialog.Close()})
  [void]$dialog.ShowDialog($f)
}
function ShowGamePerformanceMonitor {
  $name=[IO.Path]::GetFileNameWithoutExtension($script:game.Text.Trim())
  if($name -notmatch '^[A-Za-z0-9_.-]+$'){[Windows.Forms.MessageBox]::Show('Enter a game process name first.','Performance monitor')|Out-Null;return}
  $dialog=New-Object Windows.Forms.Form;$script:performanceDialog=$dialog
  $dialog.Text=('Game performance monitor — '+$name);$dialog.Size=New-Object Drawing.Size(700,390);$dialog.StartPosition='CenterParent'
  $dialog.BackColor=[Drawing.Color]::FromArgb(29,35,45);$dialog.ForeColor=[Drawing.Color]::Gainsboro
  $status=New-Object Windows.Forms.Label;$status.Text='Samples every 2.5 seconds. Start monitoring when the game is running.';$status.Location='15,15';$status.Size='650,40';$dialog.Controls.Add($status)
  $output=New-Object Windows.Forms.TextBox;$output.Multiline=$true;$output.ReadOnly=$true;$output.ScrollBars='Vertical';$output.Font=New-Object Drawing.Font('Consolas',9);$output.Location='15,60';$output.Size='650,225';$output.Anchor='Top,Bottom,Left,Right';$dialog.Controls.Add($output)
  $start=New-Object Windows.Forms.Button;$start.Text='Start monitoring';$start.Location='15,300';$start.Size='145,35';$dialog.Controls.Add($start)
  $stop=New-Object Windows.Forms.Button;$stop.Text='Stop and save';$stop.Location='175,300';$stop.Size='145,35';$stop.Enabled=$false;$dialog.Controls.Add($stop)
  $close=New-Object Windows.Forms.Button;$close.Text='Close';$close.Location='530,300';$close.Size='135,35';$dialog.Controls.Add($close)
  $script:performanceName=$name;$script:performanceOutput=$output;$script:performanceStatus=$status;$script:performanceStart=$start;$script:performanceStop=$stop;$script:performanceState=$null
  $script:performanceTimer=New-Object Windows.Forms.Timer;$script:performanceTimer.Interval=2500
  $script:performanceTimer.Add_Tick({
    $st=$script:performanceState;if(-not $st){return};$now=[DateTime]::UtcNow;$elapsed=($now-$st.LastUtc).TotalSeconds;if($elapsed -le 0){return}
    $cpu=0.0;$ram=0L;$count=0
    foreach($p in @(Get-Process -Name $st.Name -ErrorAction SilentlyContinue)){try{$k=[string]$p.Id;$v=$p.TotalProcessorTime.TotalSeconds;if($st.Prev.ContainsKey($k)){$d=$v-[double]$st.Prev[$k];if($d -ge 0){$cpu+=$d}};$st.Prev[$k]=$v;$ram+=[long]$p.WorkingSet64;$count++}catch{}}
    $cores=[Math]::Max(1,[int]$env:NUMBER_OF_PROCESSORS);$pct=[Math]::Round(($cpu/$elapsed/$cores)*100,1);$mb=[Math]::Round($ram/1MB,1)
    $sample=[pscustomobject]@{TimestampUtc=$now.ToString('o');ProcessName=$st.Name;ProcessCount=$count;CpuPercent=$pct;WorkingSetMB=$mb};$st.Samples.Add($sample)
    try{$sample|ConvertTo-Json -Compress|Add-Content -LiteralPath $st.Path -Encoding UTF8}catch{Log ('Game monitor save failed: '+$_.Exception.Message)}
    $st.LastUtc=$now;$script:performanceOutput.AppendText(('{0} CPU {1}% RAM {2} MB processes {3}' -f $now.ToLocalTime().ToString('HH:mm:ss'),$pct,$mb,$count)+[Environment]::NewLine)
    $script:performanceStatus.Text=('Monitoring '+$st.Name+' — '+$st.Samples.Count+' samples; CPU normalized across '+$cores+' logical processors.')
    if($count -eq 0){$script:performanceTimer.Stop();$script:performanceStart.Enabled=$false;$script:performanceStop.Enabled=$true;$script:performanceStatus.Text='Game process exited. Press Stop and save to view the session summary.'}
  })
  $start.Add_Click({
    $initial=@(Get-Process -Name $script:performanceName -ErrorAction SilentlyContinue)
    if($initial.Count -eq 0){[Windows.Forms.MessageBox]::Show('The selected game is not running. Start it first, then try again.','Performance monitor')|Out-Null;return}
    $path=Join-Path $env:LOCALAPPDATA 'UHD620Overdrive\game-performance.jsonl';$dir=Split-Path -Parent $path;if(-not(Test-Path -LiteralPath $dir)){New-Item -ItemType Directory -Path $dir -Force|Out-Null}
    $previous=@{};foreach($p in $initial){try{$previous[[string]$p.Id]=$p.TotalProcessorTime.TotalSeconds}catch{}}
    $script:performanceState=[pscustomobject]@{Name=$script:performanceName;Path=$path;Prev=$previous;LastUtc=[DateTime]::UtcNow;Samples=(New-Object 'System.Collections.Generic.List[object]')}
    $script:performanceTimer.Start();$script:performanceStart.Enabled=$false;$script:performanceStop.Enabled=$true;$script:performanceStatus.Text=('Recording to '+$path);$script:performanceOutput.AppendText(('Started '+(Get-Date).ToString('s'))+[Environment]::NewLine);Log ('Started game monitor for '+$script:performanceName)
  })
  $stop.Add_Click({
    $script:performanceTimer.Stop();$st=$script:performanceState
    if($st -and $st.Samples.Count -gt 0){$cp=@($st.Samples|ForEach-Object{$_.CpuPercent});$mm=@($st.Samples|ForEach-Object{$_.WorkingSetMB});$summary=('Session: {0} samples; CPU avg/peak {1}%/{2}%; RAM avg/peak {3}/{4} MB.' -f $st.Samples.Count,[Math]::Round(($cp|Measure-Object -Average).Average,1),[Math]::Round(($cp|Measure-Object -Maximum).Maximum,1),[Math]::Round(($mm|Measure-Object -Average).Average,1),[Math]::Round(($mm|Measure-Object -Maximum).Maximum,1));$script:performanceOutput.AppendText($summary+[Environment]::NewLine);Log $summary}else{$script:performanceOutput.AppendText('No samples captured.'+[Environment]::NewLine)}
    $script:performanceStart.Enabled=$true;$script:performanceStop.Enabled=$false;$script:performanceStatus.Text='Monitoring stopped. Captured samples remain in the local JSONL log.'
  })
  $close.Add_Click({$script:performanceTimer.Stop();$script:performanceState=$null;$script:performanceDialog.Close()})
  $dialog.Add_FormClosing({if($script:performanceTimer){$script:performanceTimer.Stop();$script:performanceTimer.Dispose()};$script:performanceState=$null})
  [void]$dialog.ShowDialog($f)
}
function GetGamePerformanceSessions {
  $path=Join-Path $env:LOCALAPPDATA 'UHD620Overdrive\game-performance.jsonl'
  $sessions=New-Object 'System.Collections.Generic.List[object]'
  if(-not(Test-Path -LiteralPath $path)){return @()}
  $current=$null
  foreach($line in (Get-Content -LiteralPath $path -ErrorAction SilentlyContinue)){
    if([string]::IsNullOrWhiteSpace($line)){continue}
    try{$sample=$line|ConvertFrom-Json -ErrorAction Stop}catch{continue}
    if(-not $sample.TimestampUtc -or -not $sample.ProcessName){continue}
    try{$stamp=[DateTime]::Parse([string]$sample.TimestampUtc,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::RoundtripKind)}catch{continue}
    $newSession=$false
    if(-not $current){$newSession=$true}
    elseif([string]$sample.ProcessName -ne $current.ProcessName){$newSession=$true}
    elseif(($stamp-$current.LastSample).TotalSeconds -gt 15){$newSession=$true}
    if($newSession){
      $current=[pscustomobject]@{ProcessName=[string]$sample.ProcessName;Start=$stamp;End=$stamp;LastSample=$stamp;Samples=(New-Object 'System.Collections.Generic.List[object]')}
      $sessions.Add($current)
    }
    $cpuValue=0.0;$ramValue=0.0
    try{$cpuValue=[double]$sample.CpuPercent}catch{}
    try{$ramValue=[double]$sample.WorkingSetMB}catch{}
    $current.Samples.Add([pscustomobject]@{CpuPercent=$cpuValue;WorkingSetMB=$ramValue;Timestamp=$stamp})
    $current.End=$stamp;$current.LastSample=$stamp
  }
  return @($sessions.ToArray())
}
function ShowGamePerformanceHistory {
  $dialog=New-Object Windows.Forms.Form
  $dialog.Text='Game performance history'
  $dialog.Size=New-Object Drawing.Size(850,570)
  $dialog.StartPosition='CenterParent'
  $dialog.BackColor=[Drawing.Color]::FromArgb(29,35,45)
  $dialog.ForeColor=[Drawing.Color]::Gainsboro
  $hint=New-Object Windows.Forms.Label
  $hint.Text='Sessions are inferred from sample timestamps and process names. Select one session for details or two to compare.'
  $hint.Location='15,12';$hint.Size='800,35';$dialog.Controls.Add($hint)
  $list=New-Object Windows.Forms.ListBox
  $list.Location='15,55';$list.Size='805,220';$list.SelectionMode='MultiExtended'
  $list.Anchor='Top,Left,Right';$dialog.Controls.Add($list)
  $details=New-Object Windows.Forms.TextBox
  $details.Location='15,290';$details.Size='805,190';$details.Multiline=$true
  $details.ReadOnly=$true;$details.ScrollBars='Vertical'
  $details.Font=New-Object Drawing.Font('Consolas',9)
  $details.Anchor='Top,Bottom,Left,Right';$dialog.Controls.Add($details)
  $refresh=New-Object Windows.Forms.Button
  $refresh.Text='Refresh history';$refresh.Location='15,490';$refresh.Size='145,35';$dialog.Controls.Add($refresh)
  $compare=New-Object Windows.Forms.Button
  $compare.Text='Compare selected';$compare.Location='175,490';$compare.Size='155,35';$dialog.Controls.Add($compare)
  $close=New-Object Windows.Forms.Button
  $close.Text='Close';$close.Location='685,490';$close.Size='135,35';$dialog.Controls.Add($close)
  $script:historyList=$list;$script:historyDetails=$details;$script:historySessions=@()
  $refresh.Add_Click({
    $script:historySessions=@(GetGamePerformanceSessions)
    $script:historyList.Items.Clear()
    foreach($session in $script:historySessions){
      $cpu=@($session.Samples|ForEach-Object{[double]$_.CpuPercent})
      $ram=@($session.Samples|ForEach-Object{[double]$_.WorkingSetMB})
      $avgCpu=[Math]::Round(($cpu|Measure-Object -Average).Average,1)
      $peakCpu=[Math]::Round(($cpu|Measure-Object -Maximum).Maximum,1)
      $avgRam=[Math]::Round(($ram|Measure-Object -Average).Average,1)
      $peakRam=[Math]::Round(($ram|Measure-Object -Maximum).Maximum,1)
      $session|Add-Member -NotePropertyName AverageCpu -NotePropertyValue $avgCpu -Force
      $session|Add-Member -NotePropertyName PeakCpu -NotePropertyValue $peakCpu -Force
      $session|Add-Member -NotePropertyName AverageRam -NotePropertyValue $avgRam -Force
      $session|Add-Member -NotePropertyName PeakRam -NotePropertyValue $peakRam -Force
      $label=('{0} | {1} | {2} samples | CPU avg/peak {3}/{4}% | RAM avg/peak {5}/{6} MB' -f $session.ProcessName,$session.Start.ToLocalTime().ToString('yyyy-MM-dd HH:mm'),$session.Samples.Count,$avgCpu,$peakCpu,$avgRam,$peakRam)
      [void]$script:historyList.Items.Add($label)
    }
    if($script:historySessions.Count -eq 0){$script:historyDetails.Text='No recorded game sessions found. Start the Performance Monitor while a game is running.'}
    else{$script:historyDetails.Text=('Loaded {0} inferred sessions from the local performance log.' -f $script:historySessions.Count)}
  })
  $list.Add_SelectedIndexChanged({
    $indices=@($script:historyList.SelectedIndices)
    if($indices.Count -eq 1){
      $session=$script:historySessions[[int]$indices[0]]
      $nl=[Environment]::NewLine
      $script:historyDetails.Text=('Game: {0}{8}Start: {1}{8}End: {2}{8}Samples: {3}{8}Average CPU: {4}%{8}Peak CPU: {5}%{8}Average working set: {6} MB{8}Peak working set: {7} MB{8}{8}CPU is process CPU time normalized to total logical CPU capacity. RAM is aggregate working set.' -f $session.ProcessName,$session.Start.ToLocalTime(),$session.End.ToLocalTime(),$session.Samples.Count,$session.AverageCpu,$session.PeakCpu,$session.AverageRam,$session.PeakRam,$nl)
    }
  })
  $compare.Add_Click({
    $indices=@($script:historyList.SelectedIndices)
    if($indices.Count -ne 2){[Windows.Forms.MessageBox]::Show('Select exactly two sessions to compare.','Performance history')|Out-Null;return}
    $one=$script:historySessions[[int]$indices[0]];$two=$script:historySessions[[int]$indices[1]]
    $cpuDelta=[Math]::Round(($two.AverageCpu-$one.AverageCpu),1)
    $ramDelta=[Math]::Round(($two.AverageRam-$one.AverageRam),1)
    $cpuWord=if($cpuDelta -lt 0){'lower'}elseif($cpuDelta -gt 0){'higher'}else{'unchanged'}
    $ramWord=if($ramDelta -lt 0){'lower'}elseif($ramDelta -gt 0){'higher'}else{'unchanged'}
    $nl=[Environment]::NewLine
    $script:historyDetails.Text=('Session A: {0} — {1}{8}Session B: {2} — {3}{8}{8}Average CPU: {4}% vs {5}% ({6} {7} percentage points){8}Average working set: {9} MB vs {10} MB ({11} {12} MB){8}{8}This compares recorded process CPU and RAM only. It does not establish FPS, GPU load, temperatures, or causation.' -f $one.ProcessName,$one.Start.ToLocalTime(),$two.ProcessName,$two.Start.ToLocalTime(),$one.AverageCpu,$two.AverageCpu,$cpuDelta,$cpuWord,$nl,$one.AverageRam,$two.AverageRam,[Math]::Abs($ramDelta),$ramWord)
  })
  $close.Add_Click({$dialog.Close()})
  $refresh.PerformClick()
  [void]$dialog.ShowDialog($f)
}
function GetLiveSystemSnapshot {
  $stamp=(Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
  $cpuLoad=$null
  try{
    $processors=@(Get-CimInstance Win32_Processor -ErrorAction Stop)
    if($processors.Count -gt 0){
      $loads=@($processors|Where-Object {$null -ne $_.LoadPercentage}|ForEach-Object {[double]$_.LoadPercentage})
      if($loads.Count -gt 0){$cpuLoad=[math]::Round(($loads|Measure-Object -Average).Average,1)}
    }
  }catch{Log "Live CPU sample unavailable: $($_.Exception.Message)"}
  $memory=$null
  try{
    $os=Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    $total=[math]::Round($os.TotalVisibleMemorySize/1MB,2)
    $available=[math]::Round($os.FreePhysicalMemory/1MB,2)
    $memory=[pscustomobject]@{TotalGB=$total;AvailableGB=$available;UsedGB=[math]::Round($total-$available,2);UsedPercent=if($total -gt 0){[math]::Round(100*($total-$available)/$total,1)}else{$null}}
  }catch{Log "Live memory sample unavailable: $($_.Exception.Message)"}
  $battery=@()
  try{$battery=@(Get-CimInstance Win32_Battery -ErrorAction Stop|ForEach-Object {[pscustomobject]@{Name=$_.Name;ChargePercent=$_.EstimatedChargeRemaining;Status=[string]$_.Status;EstimatedRuntimeMinutes=$_.EstimatedRunTime}})}catch{Log "Live battery sample unavailable: $($_.Exception.Message)"}
  $volumes=@()
  try{$volumes=@(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction Stop|ForEach-Object {[pscustomobject]@{Drive=$_.DeviceID;FreeGB=if($_.FreeSpace){[math]::Round($_.FreeSpace/1GB,1)}else{0};SizeGB=if($_.Size){[math]::Round($_.Size/1GB,1)}else{$null}}})}catch{Log "Live disk sample unavailable: $($_.Exception.Message)"}
  $power='Unavailable'
  try{$power=(powercfg /getactivescheme 2>$null)-join ' '}catch{}
  [pscustomobject]@{SampledAt=$stamp;CpuLoadPercent=$cpuLoad;Memory=$memory;Battery=$battery;FixedVolumes=$volumes;ActivePowerPlan=$power;GpuUtilization='Not queried: no reliable GPU utilization provider is configured.';Temperature='Not available from this Windows inventory.'}
}
function UpdateLiveSystemMonitor {
  if(-not $script:liveMonitorOutput){return}
  try{
    $snapshot=GetLiveSystemSnapshot
    $script:liveMonitorOutput.Text=$snapshot|ConvertTo-Json -Depth 5
  }catch{$script:liveMonitorOutput.Text="Live monitor sample failed: $($_.Exception.Message)"}
}
function ShowGameOptimizationAdvisor {
  $dialog=New-Object Windows.Forms.Form
  $dialog.Text='Game optimization advisor'
  $dialog.Size=New-Object Drawing.Size(780,540)
  $dialog.StartPosition='CenterParent'
  $dialog.BackColor=[Drawing.Color]::FromArgb(29,35,45)
  $dialog.ForeColor=[Drawing.Color]::Gainsboro
  $intro=New-Object Windows.Forms.Label
  $intro.Text='Evidence-based suggestions from your recorded sessions and Intel UHD 620 profile. Nothing is changed automatically.'
  $intro.Location='15,12';$intro.Size='735,40';$dialog.Controls.Add($intro)
  $report=New-Object Windows.Forms.TextBox
  $report.Location='15,60';$report.Size='735,385';$report.Multiline=$true
  $report.ReadOnly=$true;$report.ScrollBars='Vertical'
  $report.Font=New-Object Drawing.Font('Consolas',9)
  $report.Anchor='Top,Bottom,Left,Right';$dialog.Controls.Add($report)
  $close=New-Object Windows.Forms.Button
  $close.Text='Close';$close.Location='615,455';$close.Size='135,35';$dialog.Controls.Add($close)
  $sessions=@(GetGamePerformanceSessions)
  if($sessions.Count -eq 0){
    $nl=[Environment]::NewLine
    $report.Text=('No performance sessions are recorded yet.'+$nl+$nl+'Start a game, open Gaming > Performance Monitor, and record a session first.'+$nl+$nl+'UHD 620 starting point:'+$nl+'- Try 1280x720 and Low preset for demanding games.'+$nl+'- Lower shadows, ambient occlusion, reflections, and antialiasing first.'+$nl+'- Try a 30 FPS cap if frame pacing is uneven.'+$nl+'- Keep textures at Low or Medium depending on stability.')
  }else{
    $latest=$sessions[$sessions.Count-1]
    $cpu=@($latest.Samples|ForEach-Object{[double]$_.CpuPercent})
    $ram=@($latest.Samples|ForEach-Object{[double]$_.WorkingSetMB})
    $avgCpu=[Math]::Round(($cpu|Measure-Object -Average).Average,1)
    $peakCpu=[Math]::Round(($cpu|Measure-Object -Maximum).Maximum,1)
    $avgRam=[Math]::Round(($ram|Measure-Object -Average).Average,1)
    $peakRam=[Math]::Round(($ram|Measure-Object -Maximum).Maximum,1)
    $previous=$null
    for($n=$sessions.Count-2;$n -ge 0;$n--){if($sessions[$n].ProcessName -eq $latest.ProcessName){$previous=$sessions[$n];break}}
    $lines=New-Object 'System.Collections.Generic.List[string]'
    $lines.Add(('GAME: {0}' -f $latest.ProcessName))
    $lines.Add(('LATEST SESSION: {0} | {1} samples' -f $latest.Start.ToLocalTime().ToString('yyyy-MM-dd HH:mm'),$latest.Samples.Count))
    $lines.Add(('CPU average / peak: {0}% / {1}%' -f $avgCpu,$peakCpu))
    $lines.Add(('Working-set RAM average / peak: {0} / {1} MB' -f $avgRam,$peakRam))
    $lines.Add('')
    $lines.Add('RECOMMENDED STARTING SETTINGS FOR INTEL UHD 620')
    $lines.Add('- Resolution: start at 1280x720 for demanding 3D games.')
    $lines.Add('- Preset: Low; raise individual settings only after a stable test.')
    $lines.Add('- Lower shadows, ambient occlusion, reflections, and antialiasing first.')
    $lines.Add('- Try a 30 FPS cap when frame pacing is uneven; use 60 only if stable.')
    $lines.Add('- Textures: Low or Medium depending on visual glitches and memory pressure.')
    $lines.Add('')
    $lines.Add('SESSION-BASED OBSERVATIONS')
    if($latest.Samples.Count -lt 5){$lines.Add('- This session has fewer than five samples; collect a longer run before comparing.')}
    if($previous){
      $oldCpu=@($previous.Samples|ForEach-Object{[double]$_.CpuPercent})
      $oldRam=@($previous.Samples|ForEach-Object{[double]$_.WorkingSetMB})
      $oldAvgCpu=[Math]::Round(($oldCpu|Measure-Object -Average).Average,1)
      $oldAvgRam=[Math]::Round(($oldRam|Measure-Object -Average).Average,1)
      $cpuDiff=[Math]::Round($avgCpu-$oldAvgCpu,1)
      $ramDiff=[Math]::Round($avgRam-$oldAvgRam,1)
      $lines.Add(('Compared with previous recorded {0} session:' -f $latest.ProcessName))
      $lines.Add(('  Average process CPU: {0}% vs {1}% ({2:+0.0;-0.0;0.0} percentage points)' -f $avgCpu,$oldAvgCpu,$cpuDiff))
      $lines.Add(('  Average working set: {0} MB vs {1} MB ({2:+0.0;-0.0;0.0} MB)' -f $avgRam,$oldAvgRam,$ramDiff))
      if($cpuDiff -ge 5){$lines.Add('- Process CPU rose noticeably. If gameplay felt worse too, test an in-game FPS cap and reduce CPU-heavy view distance, crowd, or simulation settings where available.')}
      elseif($cpuDiff -le -5){$lines.Add('- Process CPU was lower. Keep the same scene and frame cap in future tests to make comparisons more meaningful.')}
      else{$lines.Add('- Process CPU was broadly similar to the previous session.')}
      if($ramDiff -ge 150){$lines.Add('- Process working-set RAM increased. If the game stutters or system memory is tight, try one-step-lower textures and close unused browser tabs.')}
      elseif($ramDiff -le -150){$lines.Add('- Process working-set RAM was lower than the previous session.')}
      else{$lines.Add('- Process working-set RAM was broadly similar to the previous session.')}
    }else{$lines.Add('- No earlier session for this game was found. Record another session under similar gameplay conditions to compare.')}
    $lines.Add('')
    $lines.Add('IMPORTANT LIMITS')
    $lines.Add('- Process CPU percentage is normalized across logical processors; it is not total system CPU usage.')
    $lines.Add('- Working set is memory currently resident for this process group, not total system memory pressure.')
    $lines.Add('- GPU utilization, temperatures, FPS, frame times, and the exact game scene are not measured.')
    $lines.Add('- These observations do not prove a bottleneck or that a setting caused a change.')
    $report.Text=$lines -join [Environment]::NewLine
  }
  $close.Add_Click({$dialog.Close()})
  [void]$dialog.ShowDialog($f)
}
function ShowGameGraphicsGuide {
  $name=[IO.Path]::GetFileNameWithoutExtension($script:game.Text.Trim())
  if($name -notmatch '^[A-Za-z0-9_.-]+$'){
    [Windows.Forms.MessageBox]::Show('Enter a valid game process name or load a saved profile first.','Graphics guide')|Out-Null
    return
  }
  $resolution=[string]$script:gameResolution.SelectedItem
  $preset=[string]$script:gameGraphicsPreset.SelectedItem
  if($resolution -notin @('1280x720','1366x768','1600x900','Native / game default')){$resolution='1280x720'}
  if($preset -notin @('Low','Balanced')){$preset='Low'}
  if($name -match '(?i)^foxhole$'){
    $lines=@(
      'GAME: FOXHOLE — INTEL UHD 620 STARTER PROFILE'
      'Hardware target: Core i5-8365U, Intel UHD Graphics 620, 16 GB RAM'
      'Starting resolution: 1280x720'
      'Graphics preset: Low'
      'Process priority: Normal (no priority boost applied by default)'
      ''
      'IN-GAME TUNING'
      '- Start with the lowest available overall graphics preset.'
      '- Reduce or disable shadows and other expensive visual effects first.'
      '- Keep anti-aliasing and post-processing at Off or Low where those options exist.'
      '- Start with a 30 FPS in-game cap if the game offers one; remove the cap only to test whether frame pacing remains stable.'
      '- Keep textures Low initially; test Medium only if system memory remains available and stutter does not increase.'
      '- Use 1280x720 first. Try a higher resolution only after the busy-scene test is stable.'
      ''
      'REPEATABLE TEST PLAN'
      '1. Plug the laptop into AC power and use the same Windows power plan for every comparison.'
      '2. Record a 3–5 minute quiet-area session.'
      '3. Record a similar-length ordinary frontline session.'
      '4. Record a similar-length busy battle session.'
      '5. Compare frame-pacing captures plus perceived smoothness; keep scenes and conditions as consistent as possible.'
      ''
      'IMPORTANT LIMITS'
      '- UHD 620 is below Foxhole published minimum GPU requirements; no target FPS can be promised.'
      '- Frame pacing captures do not measure GPU utilization or temperatures.'
      '- Process CPU/RAM history alone cannot prove a graphics bottleneck or a specific FPS improvement.'
      '- Detection may show a different executable name on your Steam installation. Use Detect running apps while Foxhole is open and select the actual game process if needed.'
      '- This profile does not edit Foxhole configuration files or force graphics settings.'
    )
    [Windows.Forms.MessageBox]::Show(($lines -join [Environment]::NewLine),'Foxhole UHD 620 starter profile',[Windows.Forms.MessageBoxButtons]::OK,[Windows.Forms.MessageBoxIcon]::Information)|Out-Null
    Log 'Displayed Foxhole-specific UHD 620 tuning and repeatable test guidance.'
    return
  }
  $lines=@(
    "Game: $name"
    "Suggested resolution: $resolution"
    "Suggested preset: $preset"
    ''
    'Use in-game graphics options as the starting point:'
    'Shadows: Low or Off'
    'Ambient occlusion and reflections: Off or Low'
    'Anti-aliasing: Off or the lowest option'
    'Textures: Medium if memory use remains stable; otherwise Low'
    'Frame rate: use a stable in-game cap if frame pacing is uneven'
    ''
    'This guide does not edit game files or change graphics settings automatically. Windows has no universal safe interface for changing every game internal graphics options.'
  )
  [Windows.Forms.MessageBox]::Show(($lines -join [Environment]::NewLine),'Per-game graphics guide',[Windows.Forms.MessageBoxButtons]::OK,[Windows.Forms.MessageBoxIcon]::Information)|Out-Null
  Log "Displayed manual graphics guidance for $name ($resolution; $preset)."
}
function DeleteGameProfile {
  $index=$script:gameProfileList.SelectedIndex
  if($index -lt 0 -or $index -ge $script:gameProfiles.Count){return}
  $profile=$script:gameProfiles[$index]
  $answer=[Windows.Forms.MessageBox]::Show("Delete the saved profile for $($profile.ProcessName)? This does not affect a running game.",'Delete game profile',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question)
  if($answer -ne [Windows.Forms.DialogResult]::Yes){return}
  $profiles=@(GetGameProfiles|Where-Object {$_.ProcessName -ine $profile.ProcessName})
  SaveGameProfiles $profiles
  RefreshGameProfiles
  Log "Deleted game profile for $($profile.ProcessName)."
}
function GetRunningGameProcesses {
  $name=[IO.Path]::GetFileNameWithoutExtension($script:game.Text.Trim())
  if($name -notmatch '^[A-Za-z0-9_.-]+$'){return @()}
  return @(Get-Process -Name $name -ErrorAction SilentlyContinue)
}
function RefreshGameProcessStatus {
  if(-not $script:gameProcessStatus){return}
  foreach($key in @($script:gamePriorityRecovery.Keys)){
    $stillRunning=Get-Process -Id ([int]$key) -ErrorAction SilentlyContinue
    if(-not $stillRunning){
      $record=$script:gamePriorityRecovery[[int]$key]
      Log "Game process $($record.ProcessName) PID $key exited; Windows discarded its temporary priority setting."
      $script:gamePriorityRecovery.Remove([int]$key)
    }
  }
  $processes=@(GetRunningGameProcesses)
  if($processes.Count -eq 0){$script:gameProcessStatus.Text='No matching game process currently detected.'}
  else{$script:gameProcessStatus.Text=($processes|ForEach-Object {"$($_.ProcessName) (PID $($_.Id)) — $($_.PriorityClass)"}) -join [Environment]::NewLine}
}
function GamePriority {
  $name=[IO.Path]::GetFileNameWithoutExtension($script:game.Text.Trim())
  if($name -notmatch '^[A-Za-z0-9_.-]+$'){[Windows.Forms.MessageBox]::Show('Enter a valid game process name, without .exe.','Gaming')|Out-Null;return}
  $processes=@(GetRunningGameProcesses)
  if($processes.Count -eq 0){[Windows.Forms.MessageBox]::Show("No running process named $name was found. Start the game first.",'Gaming')|Out-Null;RefreshGameProcessStatus;return}
  $priority=[string]$script:gamePriority.SelectedItem
  if($priority -notin @('Normal','AboveNormal')){$priority='AboveNormal'}
  foreach($process in $processes){
    try{
      $current=Get-Process -Id $process.Id -ErrorAction Stop
      if(-not $script:gamePriorityRecovery.ContainsKey([int]$current.Id)){
        $script:gamePriorityRecovery[[int]$current.Id]=[pscustomobject]@{ProcessName=$current.ProcessName;OriginalPriority=[string]$current.PriorityClass;AppliedPriority=$priority}
      }
      $current.PriorityClass=$priority
      Log "Game profile applied: $($current.ProcessName) PID $($current.Id), $($script:gamePriorityRecovery[[int]$current.Id].OriginalPriority) to $priority."
    }catch{Log "Game priority change failed: $($_.Exception.Message)"}
  }
  RefreshGameProcessStatus
}
function RestoreGamePriorities {
  foreach($key in @($script:gamePriorityRecovery.Keys)){
    $record=$script:gamePriorityRecovery[$key]
    try{
      $process=Get-Process -Id ([int]$key) -ErrorAction Stop
      $original=[System.Enum]::Parse([System.Diagnostics.ProcessPriorityClass],[string]$record.OriginalPriority)
      $process.PriorityClass=$original
      Log "Restored game priority: $($record.ProcessName) PID $key to $($record.OriginalPriority)."
    }catch{Log "Game process PID $key exited or priority restore failed: $($_.Exception.Message)"}
    $script:gamePriorityRecovery.Remove([int]$key)
  }
  RefreshGameProcessStatus
}
$f=New-Object Windows.Forms.Form
$f.Text='UHD 620 Overdrive';$f.Size=New-Object Drawing.Size(940,690);$f.MinimumSize=New-Object Drawing.Size(820,580);$f.StartPosition='CenterScreen'
$f.BackColor=[Drawing.Color]::FromArgb(20,24,32);$f.ForeColor=[Drawing.Color]::Gainsboro

function GetLiveSystemSnapshot {
  $cpuPercent=$null
  $cpuSource='Unavailable'
  try{
    $cpuSample=Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -ErrorAction Stop
    if($null -ne $cpuSample.PercentProcessorTime){$cpuPercent=[Math]::Max(0,[Math]::Min(100,[double]$cpuSample.PercentProcessorTime));$cpuSource='Windows performance provider'}
  }catch{}
  if($null -eq $cpuPercent){
    try{$cpu=Get-CimInstance Win32_Processor -ErrorAction Stop|Select-Object -First 1;if($null -ne $cpu.LoadPercentage){$cpuPercent=[Math]::Max(0,[Math]::Min(100,[double]$cpu.LoadPercentage));$cpuSource='Win32_Processor snapshot (fallback)'}}catch{}
  }
  $memoryPercent=$null;$usedGB=$null;$availableGB=$null;$totalGB=$null
  try{
    $os=Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    $totalKB=[double]$os.TotalVisibleMemorySize;$freeKB=[double]$os.FreePhysicalMemory
    if($totalKB -gt 0){$totalGB=[Math]::Round($totalKB/1MB,2);$availableGB=[Math]::Round($freeKB/1MB,2);$usedGB=[Math]::Round(($totalKB-$freeKB)/1MB,2);$memoryPercent=[Math]::Max(0,[Math]::Min(100,[Math]::Round(100*($totalKB-$freeKB)/$totalKB,1)))}
  }catch{}
  $battery=$null
  try{
    $b=Get-CimInstance Win32_Battery -ErrorAction Stop|Select-Object -First 1
    if($b){$battery=[pscustomobject]@{Name=$b.Name;ChargePercent=$b.EstimatedChargeRemaining;Status=[string]$b.Status;BatteryStatus=$b.BatteryStatus;EstimatedMinutes=$b.EstimatedRunTime}}
  }catch{}
  $power='Unavailable'
  try{$power=((& powercfg.exe /getactivescheme 2>$null) -join ' ').Trim();if(-not $power){$power='Unavailable'}}catch{}
  [pscustomobject]@{Collected=(Get-Date);CpuPercent=$cpuPercent;CpuSource=$cpuSource;MemoryPercent=$memoryPercent;MemoryUsedGB=$usedGB;MemoryAvailableGB=$availableGB;MemoryTotalGB=$totalGB;Battery=$battery;PowerPlan=$power;GpuTelemetry='Not available through this dashboard; no GPU utilization or temperature is inferred.'}
}
function UpdateLiveMonitor {
  if(-not $script:liveCpuValue){return}
  try{
    $snapshot=GetLiveSystemSnapshot
    if($null -ne $snapshot.CpuPercent){
      $script:liveCpuValue.Text=('{0:N0}%' -f $snapshot.CpuPercent)
      $script:liveCpuBar.Value=[int][Math]::Round($snapshot.CpuPercent)
      $script:liveCpuHistory.Add([double]$snapshot.CpuPercent)
      if($script:liveCpuHistory.Count -gt 24){$script:liveCpuHistory.RemoveAt(0)}
    }else{$script:liveCpuValue.Text='Unavailable';$script:liveCpuBar.Value=0}
    if($null -ne $snapshot.MemoryPercent){
      $script:liveMemoryValue.Text=('{0:N1}%  |  {1:N2} / {2:N2} GB used' -f $snapshot.MemoryPercent,$snapshot.MemoryUsedGB,$snapshot.MemoryTotalGB)
      $script:liveMemoryBar.Value=[int][Math]::Round($snapshot.MemoryPercent)
      $script:liveMemoryHistory.Add([double]$snapshot.MemoryPercent)
      if($script:liveMemoryHistory.Count -gt 24){$script:liveMemoryHistory.RemoveAt(0)}
    }else{$script:liveMemoryValue.Text='Unavailable';$script:liveMemoryBar.Value=0}
    if($snapshot.Battery -and $null -ne $snapshot.Battery.ChargePercent){
      $charge=[Math]::Max(0,[Math]::Min(100,[int]$snapshot.Battery.ChargePercent))
      $script:liveBatteryValue.Text=('{0}%  |  {1}  |  {2}' -f $charge,$snapshot.Battery.Status,$snapshot.Battery.Name)
      $script:liveBatteryBar.Value=$charge
      if($snapshot.Battery.EstimatedMinutes -and [int]$snapshot.Battery.EstimatedMinutes -gt 0){$script:liveBatteryValue.Text+='  |  est. '+[int]$snapshot.Battery.EstimatedMinutes+' min'}
    }else{$script:liveBatteryValue.Text='No battery data returned (desktop/provider dependent).';$script:liveBatteryBar.Value=0}
    $script:livePowerValue.Text=$snapshot.PowerPlan
    $script:liveCpuSource.Text=('CPU source: '+$snapshot.CpuSource)
    $script:liveGpuNote.Text=$snapshot.GpuTelemetry
    $script:liveUpdated.Text=('Last updated: '+$snapshot.Collected.ToString('HH:mm:ss'))
    $bars=[char[]]@('▁','▂','▃','▄','▅','▆','▇','█')
    $cpuSpark=if($script:liveCpuHistory.Count){-join @($script:liveCpuHistory|ForEach-Object{$bars[[Math]::Min(7,[Math]::Max(0,[int][Math]::Floor($_/12.51)))]})}else{'Waiting for samples'}
    $memSpark=if($script:liveMemoryHistory.Count){-join @($script:liveMemoryHistory|ForEach-Object{$bars[[Math]::Min(7,[Math]::Max(0,[int][Math]::Floor($_/12.51)))]})}else{'Waiting for samples'}
    $script:liveTrend.Text=("CPU  {0}{1}Memory  {2}{3}" -f $cpuSpark,[Environment]::NewLine,$memSpark,[Environment]::NewLine)
    $script:liveSampleCount.Text=('Rolling trend: latest {0} samples at approximately 2-second intervals.' -f $script:liveCpuHistory.Count)
  }catch{
    $script:liveUpdated.Text=('Refresh failed: '+$_.Exception.Message)
    Log ('Live monitor refresh failed: '+$_.Exception.Message)
  }
}
function SetLiveMonitorRunning([bool]$running) {
  if($running){$script:liveTimer.Start();$script:livePause.Text='Pause updates';UpdateLiveMonitor}
  else{$script:liveTimer.Stop();$script:livePause.Text='Resume updates'}
}

function GetPowerPlanEntries {
  $items=New-Object System.Collections.Generic.List[object]
  $output=& powercfg.exe /list 2>&1
  if($LASTEXITCODE -ne 0){throw "powercfg /list failed: $($output -join ' ')"}
  foreach($line in $output){
    if([string]$line -match '([A-Fa-f0-9]{8}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{12})\s+\((.*?)\)(\s+\*)?'){
      $items.Add([pscustomobject]@{Name=$matches[2].Trim();Guid=$matches[1];Active=([string]$line -match '\*')})
    }
  }
  return $items
}
function RefreshPowerPlans {
  $script:powerPlanList.Items.Clear()
  $script:powerPlans=@(GetPowerPlanEntries)
  foreach($plan in $script:powerPlans){
    $suffix=if($plan.Active){' [ACTIVE]'}else{''}
    [void]$script:powerPlanList.Items.Add("$($plan.Name)$suffix  —  $($plan.Guid)")
  }
  $script:powerPlanStatus.Text="Detected $($script:powerPlans.Count) available power plan(s)."
}
function SetSelectedPowerPlan {
  $index=$script:powerPlanList.SelectedIndex
  if($index -lt 0 -or $index -ge $script:powerPlans.Count){
    [Windows.Forms.MessageBox]::Show('Select a power plan first.','Power plan')|Out-Null;return
  }
  $plan=$script:powerPlans[$index]
  if($plan.Active){[Windows.Forms.MessageBox]::Show('That power plan is already active.','Power plan')|Out-Null;return}
  $message="Activate '$($plan.Name)'? This changes only the active Windows power plan. High-performance plans can increase heat, fan noise, and battery use."
  if([Windows.Forms.MessageBox]::Show($message,'Confirm power plan change',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning) -ne [Windows.Forms.DialogResult]::Yes){return}
  try{
    $recovery=Join-Path $Root 'PowerPlanRecovery.json'
    if(-not (Test-Path -LiteralPath $recovery)){
      $active=@($script:powerPlans|Where-Object Active|Select-Object -First 1)
      if($active.Count -eq 0){throw 'Could not identify the current active power plan; no change was made.'}
      [pscustomobject]@{PreviousGuid=$active[0].Guid;PreviousName=$active[0].Name;RecordedAt=(Get-Date).ToString('o')}|ConvertTo-Json -Depth 3|Set-Content -LiteralPath $recovery -Encoding UTF8
    }
    & powercfg.exe /setactive $plan.Guid
    if($LASTEXITCODE -ne 0){throw "Windows rejected the power plan change (exit code $LASTEXITCODE)."}
    $verified=@(GetPowerPlanEntries|Where-Object { $_.Active -and $_.Guid -eq $plan.Guid })
    if($verified.Count -ne 1){throw 'Windows did not confirm the selected plan as active. The recovery record was kept.'}
    Log "Activated and verified power plan $($plan.Name) ($($plan.Guid)); original plan saved for restore."
    RefreshPowerPlans
  }catch{
    Log "Power plan change failed: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Power plan change failed')|Out-Null
  }
}
function RestorePowerPlan {
  $recovery=Join-Path $Root 'PowerPlanRecovery.json'
  if(-not (Test-Path -LiteralPath $recovery)){
    [Windows.Forms.MessageBox]::Show('No saved previous power plan was found.','Restore power plan')|Out-Null;return
  }
  try{
    $data=Get-Content -LiteralPath $recovery -Raw|ConvertFrom-Json
    $savedGuid=[string]$data.PreviousGuid
    try{$parsedGuid=[guid]::Parse($savedGuid)}catch{throw 'The saved power-plan identifier is invalid; recovery was blocked.'}
    $available=@(GetPowerPlanEntries)
    $match=@($available|Where-Object { $_.Guid -eq $parsedGuid.ToString() })
    if($match.Count -eq 0){throw 'The previously active power plan is no longer installed. It was not recreated or modified.'}
    if([Windows.Forms.MessageBox]::Show("Restore '$($data.PreviousName)' as the active plan?",'Restore power plan',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question) -ne [Windows.Forms.DialogResult]::Yes){return}
    $guidText=$parsedGuid.ToString()
    & powercfg.exe /setactive $guidText
    if($LASTEXITCODE -ne 0){throw "Windows rejected the restore operation (exit code $LASTEXITCODE)."}
    $verified=@(GetPowerPlanEntries|Where-Object { $_.Active -and $_.Guid -eq $guidText })
    if($verified.Count -ne 1){throw 'Windows did not confirm the original plan as active. The recovery file was kept.'}
    Remove-Item -LiteralPath $recovery -Force
    Log "Restored and verified previous power plan $($data.PreviousName) ($($parsedGuid.ToString()))."
    RefreshPowerPlans
  }catch{
    Log "Power plan restore failed: $($_.Exception.Message)"
    [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Power plan restore failed')|Out-Null
  }
}

$h=New-Object Windows.Forms.Label;$h.Text='UHD 620 OVERDRIVE  |  PERFORMANCE • PRIVACY • CONTROL';$h.Font=New-Object Drawing.Font('Segoe UI',15);$h.ForeColor=[Drawing.Color]::DeepSkyBlue;$h.Location='20,15';$h.Size='850,35';$f.Controls.Add($h)
$t=New-Object Windows.Forms.TabControl;$t.Location='20,60';$t.Size='880,510';$t.Anchor='Top,Bottom,Left,Right';$f.Controls.Add($t)
function Tab($name){$p=New-Object Windows.Forms.TabPage;$p.Text=$name;$p.BackColor=[Drawing.Color]::FromArgb(29,35,45);$p.ForeColor=[Drawing.Color]::Gainsboro;$t.TabPages.Add($p)|Out-Null;return $p}
function Btn($p,$label,$x,$y,$w=180){$b=New-Object Windows.Forms.Button;$b.Text=$label;$b.Location=New-Object Drawing.Point($x,$y);$b.Size=New-Object Drawing.Size($w,38);$b.BackColor=[Drawing.Color]::FromArgb(45,91,130);$b.ForeColor='White';$p.Controls.Add($b);return $b}
$home=Tab 'Dashboard'
$intro=New-Object Windows.Forms.Label;$intro.Text='Scan first. Review changes before applying the full optimization.';$intro.Location='20,18';$intro.Size='800,30';$home.Controls.Add($intro)
$scan=Btn $home 'Scan hardware' 20 65
$full=Btn $home 'FULL OPTIMIZATION' 215 65 220
$export=Btn $home 'Export report' 450 65
$script:diag=New-Object Windows.Forms.TextBox;$script:diag.Multiline=$true;$script:diag.ReadOnly=$true;$script:diag.ScrollBars='Vertical';$script:diag.Font=New-Object Drawing.Font('Consolas',9);$script:diag.Location='20,120';$script:diag.Size='820,320';$script:diag.Anchor='Top,Bottom,Left,Right';$home.Controls.Add($script:diag)
$live=Tab 'Live Monitor'
$liveIntro=New-Object Windows.Forms.Label;$liveIntro.Text='Read-only system snapshot, refreshed about every 2 seconds. Trends show recent samples from this app session.';$liveIntro.Location='20,12';$liveIntro.Size='820,38';$live.Controls.Add($liveIntro)
$liveCpuLabel=New-Object Windows.Forms.Label;$liveCpuLabel.Text='Total CPU load:';$liveCpuLabel.Location='20,65';$liveCpuLabel.Size='150,24';$live.Controls.Add($liveCpuLabel)
$script:liveCpuValue=New-Object Windows.Forms.Label;$script:liveCpuValue.Text='Waiting...';$script:liveCpuValue.Location='190,65';$script:liveCpuValue.Size='250,24';$live.Controls.Add($script:liveCpuValue)
$script:liveCpuBar=New-Object Windows.Forms.ProgressBar;$script:liveCpuBar.Location='20,92';$script:liveCpuBar.Size='790,22';$script:liveCpuBar.Maximum=100;$live.Controls.Add($script:liveCpuBar)
$script:liveCpuSource=New-Object Windows.Forms.Label;$script:liveCpuSource.Text='CPU source: waiting';$script:liveCpuSource.Location='20,118';$script:liveCpuSource.Size='790,22';$live.Controls.Add($script:liveCpuSource)
$liveMemLabel=New-Object Windows.Forms.Label;$liveMemLabel.Text='System memory:';$liveMemLabel.Location='20,155';$liveMemLabel.Size='150,24';$live.Controls.Add($liveMemLabel)
$script:liveMemoryValue=New-Object Windows.Forms.Label;$script:liveMemoryValue.Text='Waiting...';$script:liveMemoryValue.Location='190,155';$script:liveMemoryValue.Size='600,24';$live.Controls.Add($script:liveMemoryValue)
$script:liveMemoryBar=New-Object Windows.Forms.ProgressBar;$script:liveMemoryBar.Location='20,182';$script:liveMemoryBar.Size='790,22';$script:liveMemoryBar.Maximum=100;$live.Controls.Add($script:liveMemoryBar)
$liveBatteryLabel=New-Object Windows.Forms.Label;$liveBatteryLabel.Text='Battery:';$liveBatteryLabel.Location='20,220';$liveBatteryLabel.Size='150,24';$live.Controls.Add($liveBatteryLabel)
$script:liveBatteryValue=New-Object Windows.Forms.Label;$script:liveBatteryValue.Text='Waiting...';$script:liveBatteryValue.Location='190,220';$script:liveBatteryValue.Size='600,24';$live.Controls.Add($script:liveBatteryValue)
$script:liveBatteryBar=New-Object Windows.Forms.ProgressBar;$script:liveBatteryBar.Location='20,247';$script:liveBatteryBar.Size='790,22';$script:liveBatteryBar.Maximum=100;$live.Controls.Add($script:liveBatteryBar)
$livePowerLabel=New-Object Windows.Forms.Label;$livePowerLabel.Text='Active power plan:';$livePowerLabel.Location='20,285';$livePowerLabel.Size='150,24';$live.Controls.Add($livePowerLabel)
$script:livePowerValue=New-Object Windows.Forms.Label;$script:livePowerValue.Text='Waiting...';$script:livePowerValue.Location='190,285';$script:livePowerValue.Size='620,45';$live.Controls.Add($script:livePowerValue)
$liveTrendLabel=New-Object Windows.Forms.Label;$liveTrendLabel.Text='Recent trend:';$liveTrendLabel.Location='20,335';$liveTrendLabel.Size='150,24';$live.Controls.Add($liveTrendLabel)
$script:liveTrend=New-Object Windows.Forms.TextBox;$script:liveTrend.Multiline=$true;$script:liveTrend.ReadOnly=$true;$script:liveTrend.Font=New-Object Drawing.Font('Consolas',11);$script:liveTrend.Location='190,330';$script:liveTrend.Size='620,60';$live.Controls.Add($script:liveTrend)
$script:liveSampleCount=New-Object Windows.Forms.Label;$script:liveSampleCount.Text='Rolling trend: waiting for samples.';$script:liveSampleCount.Location='20,400';$script:liveSampleCount.Size='790,22';$live.Controls.Add($script:liveSampleCount)
$script:liveGpuNote=New-Object Windows.Forms.Label;$script:liveGpuNote.Text='GPU telemetry unavailable.';$script:liveGpuNote.Location='20,425';$script:liveGpuNote.Size='790,35';$live.Controls.Add($script:liveGpuNote)
$liveRefresh=Btn $live 'Refresh now' 20 465 160;$liveRefresh.Add_Click({UpdateLiveMonitor})
$script:livePause=Btn $live 'Pause updates' 195 465 170;$live.Controls.Add($script:livePause);$script:livePause.Add_Click({SetLiveMonitorRunning (-not $script:liveTimer.Enabled)})
$script:liveUpdated=New-Object Windows.Forms.Label;$script:liveUpdated.Text='Last updated: not yet';$script:liveUpdated.Location='390,473';$script:liveUpdated.Size='420,24';$live.Controls.Add($script:liveUpdated)
$script:liveCpuHistory=New-Object 'System.Collections.Generic.List[double]'
$script:liveMemoryHistory=New-Object 'System.Collections.Generic.List[double]'
$script:liveTimer=New-Object Windows.Forms.Timer;$script:liveTimer.Interval=2000;$script:liveTimer.Add_Tick({UpdateLiveMonitor})
$script:liveTimer.Start()
UpdateLiveMonitor

$privacy=Tab 'Privacy & AI'
$pt=New-Object Windows.Forms.Label;$pt.Text='Toggle optional per-user privacy and interface preferences. Windows build and hardware are informational; Recall is not supported on this UHD 620-class PC.';$pt.Location='20,12';$pt.Size='800,42';$privacy.Controls.Add($pt)
$sb=Btn $privacy 'Refresh status' 20 58 180;$sb.Add_Click({[void](ScanPrivacyFeatures);SyncPrivacyToggles;RefreshBackupList})
$script:privacyToggles=@{}
$toggleDefs=@(
  @{Key='Advertising ID';Text='Disable advertising ID';X=20;Y=108;W=240},
  @{Key='Tailored experiences';Text='Disable tailored experiences';X=280;Y=108;W=260},
  @{Key='Content suggestions';Text='Disable consumer suggestions';X=550;Y=108;W=260},
  @{Key='Widgets icon';Text='Hide Widgets taskbar icon';X=20;Y=145;W=240},
  @{Key='Copilot policy';Text='Block Copilot (policy, if supported)';X=280;Y=145;W=360},
  @{Key='Windows tips';Text='Disable Windows tips';X=20;Y=182;W=240},
  @{Key='Suggested app installs';Text='Block suggested app installs';X=280;Y=182;W=260},
  @{Key='Settings suggestions';Text='Disable Settings suggestions';X=550;Y=182;W=260}
)
foreach($def in $toggleDefs){
  $cb=New-Object Windows.Forms.CheckBox;$cb.Text=$def.Text;$cb.Location=New-Object Drawing.Point($def.X,$def.Y);$cb.Size=New-Object Drawing.Size($def.W,28);$cb.ForeColor=[Drawing.Color]::Gainsboro;$cb.BackColor=[Drawing.Color]::FromArgb(29,35,45);$privacy.Controls.Add($cb)
  $script:privacyToggles[$def.Key]=$cb
  $key=$def.Key
  $cb.Add_CheckedChanged({
    param($sender,$eventArgs)
    if($script:loadingPrivacyToggles){return}
    try{
      if(ApplyPrivacyToggle $key $sender.Checked){RefreshBackupList}
      else{$script:loadingPrivacyToggles=$true;SyncPrivacyToggles;$script:loadingPrivacyToggles=$false}
    }catch{
      Log "Privacy toggle failed ($key): $($_.Exception.Message)"
      [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Toggle failed')|Out-Null
      $script:loadingPrivacyToggles=$true;SyncPrivacyToggles;$script:loadingPrivacyToggles=$false
    }
  }.GetNewClosure())
}
$script:loadingPrivacyToggles=$true
SyncPrivacyToggles
$script:loadingPrivacyToggles=$false
$note=New-Object Windows.Forms.Label;$note.Text='Widgets control: hides/shows its taskbar icon only. Copilot policy is edition/build dependent and does not uninstall the app. Recall/NPU and Windows build are information-only.';$note.Location='20,218';$note.Size='800,42';$privacy.Controls.Add($note)
$script:featureList=New-Object Windows.Forms.ListBox;$script:featureList.Location='20,265';$script:featureList.Size='800,80';$script:featureList.Anchor='Top,Left,Right';$privacy.Controls.Add($script:featureList)
$script:backupList=New-Object Windows.Forms.ListBox;$script:backupList.Location='20,355';$script:backupList.Size='800,80';$script:backupList.Anchor='Top,Bottom,Left,Right';$privacy.Controls.Add($script:backupList)
$rb=Btn $privacy 'Restore selected backup' 20 455 220;$rb.Add_Click({RestoreSelectedBackup})
$rf=Btn $privacy 'Refresh backups' 255 455 180;$rf.Add_Click({RefreshBackupList})
$aiTab=Tab 'AI Controls'
$aiIntro=New-Object Windows.Forms.Label
$aiIntro.Text='Manage documented Windows AI policies individually. Device-only controls are reported, not changed. Third-party AI apps require their own uninstall or settings workflow.'
$aiIntro.Location='20,12';$aiIntro.Size='820,42';$aiTab.Controls.Add($aiIntro)
$aiScan=Btn $aiTab 'Scan AI features' 20 62 180;$aiScan.Add_Click({[void](GetAIControlReport);SyncAIToggles})
$aiApps=Btn $aiTab 'Open installed apps' 215 62 190;$aiApps.Add_Click({Start-Process 'ms-settings:appsfeatures'})
$script:aiToggles=@{}
$script:loadingAIToggles=$true
$aiDefs=@(
  @{Key='Windows Copilot (legacy policy)';Text='Disable legacy Windows Copilot policy';X=20;Y=108;W=280},
  @{Key='Click to Do';Text='Disable Click to Do';X=320;Y=108;W=220},
  @{Key='Recall snapshot saving';Text='Disable Recall snapshot saving';X=550;Y=108;W=270}
)
foreach($def in $aiDefs){
  $cb=New-Object Windows.Forms.CheckBox
  $cb.Text=$def.Text;$cb.Location=New-Object Drawing.Point($def.X,$def.Y);$cb.Size=New-Object Drawing.Size($def.W,30)
  $cb.ForeColor=[Drawing.Color]::Gainsboro;$cb.BackColor=[Drawing.Color]::FromArgb(29,35,45);$aiTab.Controls.Add($cb)
  $script:aiToggles[$def.Key]=$cb
  $key=$def.Key
  $cb.Add_CheckedChanged({
    param($sender,$eventArgs)
    if($script:loadingAIToggles){return}
    try{
      if(-not (ApplyAIToggle $key $sender.Checked)){
        $script:loadingAIToggles=$true;SyncAIToggles;$script:loadingAIToggles=$false
      }
    }catch{
      Log "AI toggle failed ($key): $($_.Exception.Message)"
      [Windows.Forms.MessageBox]::Show($_.Exception.Message,'AI control failed')|Out-Null
      $script:loadingAIToggles=$true;SyncAIToggles;$script:loadingAIToggles=$false
    }
  }.GetNewClosure())
}
$script:loadingAIToggles=$true
SyncAIToggles
$script:loadingAIToggles=$false
$aiCaution=New-Object Windows.Forms.Label
$aiCaution.Text='Important: the legacy Copilot policy is deprecated and does not reliably disable the newer Copilot app. Recall policy can delete existing snapshots. Paint and Notepad AI controls are machine-wide policies and are shown in the scan only; no elevation or machine-wide registry changes are attempted.'
$aiCaution.Location='20,150';$aiCaution.Size='820,55';$aiTab.Controls.Add($aiCaution)
$script:aiReportList=New-Object Windows.Forms.ListBox
$script:aiReportList.Location='20,215';$script:aiReportList.Size='820,310';$script:aiReportList.Anchor='Top,Bottom,Left,Right';$aiTab.Controls.Add($script:aiReportList)
[void](GetAIControlReport)

$storageTab=Tab 'Storage'
$storageIntro=New-Object Windows.Forms.Label
$storageIntro.Text='Review fixed-drive capacity, free space, Windows-reported disk type and provider-reported health. No files are deleted.'
$storageIntro.Location='20,12';$storageIntro.Size='820,42';$storageTab.Controls.Add($storageIntro)
$storageRefresh=Btn $storageTab 'Scan drives' 20 60 180;$storageRefresh.Add_Click({UpdateStorageHealthReport})
$script:storageUpdated=New-Object Windows.Forms.Label;$script:storageUpdated.Text='Not scanned yet';$script:storageUpdated.Location='220,68';$script:storageUpdated.Size='600,24';$storageTab.Controls.Add($script:storageUpdated)
$script:storageOutput=New-Object Windows.Forms.TextBox
$script:storageOutput.Multiline=$true;$script:storageOutput.ReadOnly=$true;$script:storageOutput.ScrollBars='Vertical'
$script:storageOutput.Font=New-Object Drawing.Font('Consolas',9)
$script:storageOutput.Location='20,115';$script:storageOutput.Size='820,430';$script:storageOutput.Anchor='Top,Bottom,Left,Right';$storageTab.Controls.Add($script:storageOutput)
UpdateStorageHealthReport

$maintenanceTab=Tab 'Maintenance'
$maintenanceIntro=New-Object Windows.Forms.Label
$maintenanceIntro.Text='Shortcuts to built-in Windows maintenance tools. Checks open in separate windows; nothing runs automatically at startup.'
$maintenanceIntro.Location='20,12';$maintenanceIntro.Size='820,42';$maintenanceTab.Controls.Add($maintenanceIntro)
$storageSettings=Btn $maintenanceTab 'Windows Storage settings' 20 70 230
$storageSettings.Add_Click({OpenMaintenancePage 'ms-settings:storagesense' 'Storage settings'})
$windowsUpdate=Btn $maintenanceTab 'Windows Update settings' 270 70 230
$windowsUpdate.Add_Click({OpenMaintenancePage 'ms-settings:windowsupdate' 'Windows Update'})
$diskCleanup=Btn $maintenanceTab 'Open Disk Cleanup' 520 70 200
$diskCleanup.Add_Click({OpenDiskCleanup})
$maintenanceNote=New-Object Windows.Forms.Label
$maintenanceNote.Text='Integrity checks (read-only): SFC VerifyOnly checks protected system files without repairing them. DISM CheckHealth checks whether component-store corruption has already been flagged. DISM ScanHealth performs a deeper scan and can take time.'
$maintenanceNote.Location='20,135';$maintenanceNote.Size='810,65';$maintenanceTab.Controls.Add($maintenanceNote)
$sfcVerify=Btn $maintenanceTab 'Run SFC verify-only' 20 220 220
$sfcVerify.Add_Click({StartMaintenanceCheck 'SFC Verify'})
$dismCheck=Btn $maintenanceTab 'DISM CheckHealth' 260 220 220
$dismCheck.Add_Click({StartMaintenanceCheck 'DISM Check'})
$dismScan=Btn $maintenanceTab 'DISM ScanHealth' 500 220 220
$dismScan.Add_Click({StartMaintenanceCheck 'DISM Scan'})
$maintenanceSafety=New-Object Windows.Forms.Label
$maintenanceSafety.Text='Each command asks for confirmation and requests elevation in a separate Command Prompt. These buttons do not run SFC /scannow, DISM /RestoreHealth, driver cleanup, registry cleaning, or automatic deletion. Read the output; close the command window when finished.'
$maintenanceSafety.Location='20,285';$maintenanceSafety.Size='810,85';$maintenanceTab.Controls.Add($maintenanceSafety)

$processTab=Tab 'Processes'
$processIntro=New-Object Windows.Forms.Label;$processIntro.Text='Inspect running processes, RAM use, CPU time, publisher and executable path. This tab is read-only; close applications normally. System and service processes are protected.';$processIntro.Location='20,15';$processIntro.Size='820,45';$processTab.Controls.Add($processIntro)
$processAnalyze=Btn $processTab 'Open process analyzer' 20 75 230;$processAnalyze.Add_Click({ShowProcessResourceAnalyzer})
$processNote=New-Object Windows.Forms.Label;$processNote.Text='RAM is a point-in-time working-set estimate. CPU seconds are cumulative since process start, not a live CPU percentage or proof of a bottleneck.';$processNote.Location='20,125';$processNote.Size='820,42';$processTab.Controls.Add($processNote)

$startup=Tab 'Startup'
$stIntro=New-Object Windows.Forms.Label;$stIntro.Text='Review apps configured to launch at sign-in. Disable/restore applies only to current-user Run entries; machine-wide and Startup-folder items are view-only.';$stIntro.Location='20,12';$stIntro.Size='820,42';$startup.Controls.Add($stIntro)
$stAnalyze=Btn $startup 'Analyze startup impact' 225 60 220;$stAnalyze.Add_Click({ShowStartupImpactAnalyzer})
$stRefresh=Btn $startup 'Refresh startup list' 20 60 190;$stRefresh.Add_Click({RefreshStartupList})
$script:startupList=New-Object Windows.Forms.ListBox;$script:startupList.Location='20,110';$script:startupList.Size='820,125';$script:startupList.Anchor='Top,Left,Right';$startup.Controls.Add($script:startupList)
$stDisable=Btn $startup 'Disable selected' 20 245 190;$stDisable.Add_Click({DisableSelectedStartup})
$script:disabledStartupList=New-Object Windows.Forms.ListBox;$script:disabledStartupList.Location='20,315';$script:disabledStartupList.Size='820,90';$script:disabledStartupList.Anchor='Top,Bottom,Left,Right';$startup.Controls.Add($script:disabledStartupList)
$stEnable=Btn $startup 'Re-enable selected' 20 420 190;$stEnable.Add_Click({EnableSelectedStartup})
$stNote=New-Object Windows.Forms.Label;$stNote.Text='No services are stopped, no tasks are deleted, and Windows security/update components are not touched.';$stNote.Location='230,425';$stNote.Size='600,30';$startup.Controls.Add($stNote)
$tasksTab=Tab 'Scheduled Tasks'
$taskIntro=New-Object Windows.Forms.Label;$taskIntro.Text='Review scheduled tasks. Microsoft tasks are protected and view-only; only third-party/custom tasks can be disabled. Disabling may affect updates or app maintenance.';$taskIntro.Location='20,12';$taskIntro.Size='820,42';$tasksTab.Controls.Add($taskIntro)
$taskRefresh=Btn $tasksTab 'Refresh task list' 20 60 190;$taskRefresh.Add_Click({RefreshTaskList})
$script:taskList=New-Object Windows.Forms.ListBox;$script:taskList.Location='20,110';$script:taskList.Size='820,125';$script:taskList.Anchor='Top,Left,Right';$tasksTab.Controls.Add($script:taskList)
$taskDisable=Btn $tasksTab 'Disable selected task' 20 245 210;$taskDisable.Add_Click({DisableSelectedTask})
$script:taskRecoveryList=New-Object Windows.Forms.ListBox;$script:taskRecoveryList.Location='20,315';$script:taskRecoveryList.Size='820,90';$script:taskRecoveryList.Anchor='Top,Bottom,Left,Right';$tasksTab.Controls.Add($script:taskRecoveryList)
$taskRestore=Btn $tasksTab 'Restore selected task' 20 420 210;$taskRestore.Add_Click({RestoreSelectedTask})
$taskNote=New-Object Windows.Forms.Label;$taskNote.Text='Only the enabled/disabled state is changed. Task definitions are not edited or deleted.';$taskNote.Location='250,425';$taskNote.Size='570,30';$tasksTab.Controls.Add($taskNote)

$powerTab=Tab 'Power Plan'
$powerIntro=New-Object Windows.Forms.Label;$powerIntro.Text='Choose an existing Windows power plan. The tool does not edit CPU boost, voltage, processor limits, or hidden power settings.';$powerIntro.Location='20,15';$powerIntro.Size='820,42';$powerTab.Controls.Add($powerIntro)
$powerRefresh=Btn $powerTab 'Refresh plans' 20 70 170;$powerRefresh.Add_Click({try{RefreshPowerPlans}catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Power plan scan failed')|Out-Null}})
$script:powerPlanList=New-Object Windows.Forms.ListBox;$script:powerPlanList.Location='20,125';$script:powerPlanList.Size='820,210';$script:powerPlanList.Anchor='Top,Bottom,Left,Right';$powerTab.Controls.Add($script:powerPlanList)
$powerApply=Btn $powerTab 'Activate selected plan' 20 355 210;$powerApply.Add_Click({SetSelectedPowerPlan})
$powerRestore=Btn $powerTab 'Restore previous plan' 245 355 210;$powerRestore.Add_Click({RestorePowerPlan})
$script:powerPlanStatus=New-Object Windows.Forms.Label;$script:powerPlanStatus.Text='Power plan inventory not loaded.';$script:powerPlanStatus.Location='20,415';$script:powerPlanStatus.Size='800,30';$powerTab.Controls.Add($script:powerPlanStatus)
$powerNote=New-Object Windows.Forms.Label;$powerNote.Text='A high-performance plan may increase heat, fan noise, and battery drain. Only existing plans are selected; the original active plan is saved before the first switch.';$powerNote.Location='20,450';$powerNote.Size='800,42';$powerTab.Controls.Add($powerNote)

$gamingSessionTab=Tab 'Gaming Session'
$gamingSessionIntro=New-Object Windows.Forms.Label
$gamingSessionIntro.Text='Start a reversible gaming session. The tool can switch only to an existing Windows power plan and records the original plan before making a change.'
$gamingSessionIntro.Location='20,15';$gamingSessionIntro.Size='820,48';$gamingSessionTab.Controls.Add($gamingSessionIntro)
$gamingSessionPlanLabel=New-Object Windows.Forms.Label
$gamingSessionPlanLabel.Text='Power plan for this session:'
$gamingSessionPlanLabel.Location='20,80';$gamingSessionPlanLabel.Size='240,22';$gamingSessionTab.Controls.Add($gamingSessionPlanLabel)
$script:gamingSessionPlan=New-Object Windows.Forms.ComboBox
$script:gamingSessionPlan.DropDownStyle='DropDownList';$script:gamingSessionPlan.Location='20,108';$script:gamingSessionPlan.Size='540,28';$gamingSessionTab.Controls.Add($script:gamingSessionPlan)
$script:gamingSessionStart=Btn $gamingSessionTab 'Start gaming session' 20 160 220
$script:gamingSessionStart.Add_Click({StartGamingSession})
$script:gamingSessionEnd=Btn $gamingSessionTab 'End and restore' 255 160 190
$script:gamingSessionEnd.Enabled=$false;$script:gamingSessionEnd.Add_Click({RestoreGamingSession})
$script:gamingSessionRecover=Btn $gamingSessionTab 'Recover previous session' 460 160 230
$script:gamingSessionRecover.Enabled=$false;$script:gamingSessionRecover.Add_Click({RestoreGamingSession})
$script:gamingSessionStatus=New-Object Windows.Forms.Label
$script:gamingSessionStatus.Text='Loading available power plans...'
$script:gamingSessionStatus.Location='20,215';$script:gamingSessionStatus.Size='820,55';$gamingSessionTab.Controls.Add($script:gamingSessionStatus)
$gamingSessionSafety=New-Object Windows.Forms.Label
$gamingSessionSafety.Text='This feature does not terminate apps, change process priority, disable Defender/Firewall/Windows Update, edit game files, alter CPU clocks or voltage, or promise higher FPS. High-performance plans can increase heat, fan noise and battery drain. If the app closes unexpectedly, the saved recovery button can restore the original plan next time.'
$gamingSessionSafety.Location='20,285';$gamingSessionSafety.Size='820,110';$gamingSessionTab.Controls.Add($gamingSessionSafety)
$script:gamingSessionActive=$false
RefreshGamingSessionPlans
$gamingSessionTab.Add_VisibleChanged({if($gamingSessionTab.Visible){try{RefreshGamingSessionPlans}catch{$script:gamingSessionStatus.Text=$_.Exception.Message}}})
$gaming=Tab 'Gaming'
$gl=New-Object Windows.Forms.Label;$gl.Text='Game process name (without .exe):';$gl.Location='20,20';$gl.Size='500,22';$gaming.Controls.Add($gl)
$script:game=New-Object Windows.Forms.TextBox;$script:game.Location='20,45';$script:game.Size='260,25';$gaming.Controls.Add($script:game)
$gpl=New-Object Windows.Forms.Label;$gpl.Text='Priority:';$gpl.Location='300,20';$gpl.Size='80,22';$gaming.Controls.Add($gpl)
$script:gamePriority=New-Object Windows.Forms.ComboBox;$script:gamePriority.DropDownStyle='DropDownList';$script:gamePriority.Items.AddRange([object[]]@('Normal','AboveNormal'));$script:gamePriority.SelectedItem='AboveNormal';$script:gamePriority.Location='300,45';$script:gamePriority.Size='150,25';$gaming.Controls.Add($script:gamePriority)
$foxholeProfile=Btn $gaming 'Load Foxhole profile' 20 90 200;$foxholeProfile.Add_Click({LoadFoxholeOptimizationProfile})
$gb=Btn $gaming 'Apply to running game' 235 90 200;$gb.Add_Click({GamePriority})
$gs=Btn $gaming 'Save / update profile' 450 90 200;$gs.Add_Click({SaveGameProfile})
$gr=Btn $gaming 'Restore changed priorities' 665 90 190;$gr.Add_Click({RestoreGamePriorities})
$script:gameProcessStatus=New-Object Windows.Forms.Label;$script:gameProcessStatus.Text='No matching game process currently detected.';$script:gameProcessStatus.Location='20,135';$script:gameProcessStatus.Size='800,55';$gaming.Controls.Add($script:gameProcessStatus)
$gResLabel=New-Object Windows.Forms.Label;$gResLabel.Text='Suggested resolution:';$gResLabel.Location='20,200';$gResLabel.Size='150,22';$gaming.Controls.Add($gResLabel)
$script:gameResolution=New-Object Windows.Forms.ComboBox;$script:gameResolution.DropDownStyle='DropDownList';$script:gameResolution.Items.AddRange([object[]]@('1280x720','1366x768','1600x900','Native / game default'));$script:gameResolution.SelectedItem='1280x720';$script:gameResolution.Location='20,225';$script:gameResolution.Size='190,25';$gaming.Controls.Add($script:gameResolution)
$gPresetLabel=New-Object Windows.Forms.Label;$gPresetLabel.Text='Graphics preset:';$gPresetLabel.Location='235,200';$gPresetLabel.Size='130,22';$gaming.Controls.Add($gPresetLabel)
$script:gameGraphicsPreset=New-Object Windows.Forms.ComboBox;$script:gameGraphicsPreset.DropDownStyle='DropDownList';$script:gameGraphicsPreset.Items.AddRange([object[]]@('Low','Balanced'));$script:gameGraphicsPreset.SelectedItem='Low';$script:gameGraphicsPreset.Location='235,225';$script:gameGraphicsPreset.Size='150,25';$gaming.Controls.Add($script:gameGraphicsPreset)
$gGuide=Btn $gaming 'Show graphics guide' 410 220 200;$gGuide.Add_Click({ShowGameGraphicsGuide})
$gDetect=Btn $gaming 'Detect running apps' 625 220 200;$gDetect.Add_Click({ShowDetectedGamesDialog})
$gFrameCapture=Btn $gaming 'Frame pacing capture' 690 290 170;$gFrameCapture.Add_Click({ShowFramePacingAnalyzer})
$gFrameHistory=Btn $gaming 'Frame pacing compare' 690 335 170;$gFrameHistory.Add_Click({ShowFramePacingComparison})
$gMonitor=Btn $gaming 'Performance monitor' 690 380 170;$gMonitor.Add_Click({ShowGamePerformanceMonitor})
$gHistory=Btn $gaming 'Performance history' 690 420 170;$gHistory.Add_Click({ShowGamePerformanceHistory})
$gAdvisor=Btn $gaming 'Optimization advisor' 690 460 170;$gAdvisor.Add_Click({ShowGameOptimizationAdvisor})
$gFrame=Btn $gaming 'Frame pacing analyzer' 20 510 190;$gFrame.Add_Click({ShowFramePacingAnalyzer})
$gFrameHistory=Btn $gaming 'Compare frame captures' 225 510 190;$gFrameHistory.Add_Click({ShowFramePacingComparison})
$gpl2=New-Object Windows.Forms.Label;$gpl2.Text='Saved game profiles:';$gpl2.Location='20,265';$gpl2.Size='300,22';$gaming.Controls.Add($gpl2)
$script:gameProfileList=New-Object Windows.Forms.ListBox;$script:gameProfileList.Location='20,290';$script:gameProfileList.Size='420,145';$script:gameProfileList.Anchor='Top,Left,Right';$gaming.Controls.Add($script:gameProfileList)
$script:gameProfileList.Add_SelectedIndexChanged({[void](SelectGameProfile)})
$gload=Btn $gaming 'Load selected' 465 290 180;$gload.Add_Click({[void](SelectGameProfile)})
$gdel=Btn $gaming 'Delete selected' 465 335 180;$gdel.Add_Click({DeleteGameProfile})
$grefresh=Btn $gaming 'Refresh profiles / process' 465 380 210;$grefresh.Add_Click({RefreshGameProfiles;RefreshGameProcessStatus})
$script:gameProfileStatus=New-Object Windows.Forms.Label;$script:gameProfileStatus.Text='Profiles apply only when you press Apply.';$script:gameProfileStatus.Location='20,438';$script:gameProfileStatus.Size='800,22';$gaming.Controls.Add($script:gameProfileStatus)
$gn=New-Object Windows.Forms.Label;$gn.Text='Detection lists visible app windows, not verified games. Select the correct process manually. Graphics settings remain recommendations; no game files are edited.';$gn.Location='20,462';$gn.Size='820,35';$gaming.Controls.Add($gn)
$script:gamePriorityRecovery=@{}
$script:gameProfiles=@()
$script:detectedGameCandidates=@()
RefreshGameProfiles
$script:gameMonitor=New-Object Windows.Forms.Timer;$script:gameMonitor.Interval=2500
$script:gameMonitor.Add_Tick({RefreshGameProcessStatus})
$script:gameMonitor.Start()
$gpuTab=Tab 'GPU Compatibility'
$gpuRefresh=Btn $gpuTab 'Refresh graphics report' 20 20 220;$gpuRefresh.Add_Click({RefreshGraphicsCompatibility})
$gpuHint=New-Object Windows.Forms.Label;$gpuHint.Text='Read-only adapter and driver checks plus conservative game-setting guidance. No driver, registry, clock, voltage or VRAM changes are made.';$gpuHint.Location='20,70';$gpuHint.Size='830,45';$gpuTab.Controls.Add($gpuHint)
$script:gpuOutput=New-Object Windows.Forms.TextBox;$script:gpuOutput.Multiline=$true;$script:gpuOutput.ReadOnly=$true;$script:gpuOutput.ScrollBars='Vertical';$script:gpuOutput.Font=New-Object Drawing.Font('Consolas',9);$script:gpuOutput.Location='20,125';$script:gpuOutput.Size='820,440';$script:gpuOutput.Anchor='Top,Bottom,Left,Right';$gpuTab.Controls.Add($script:gpuOutput)
RefreshGraphicsCompatibility
$deviceTab=Tab 'Driver & Device'
$deviceIntro=New-Object Windows.Forms.Label
$deviceIntro.Text='Read-only Plug-and-Play inventory: inspect device status, driver provider/version/date, INF and signature when Windows reports them. No driver changes are made.'
$deviceIntro.Location='20,12';$deviceIntro.Size='820,42';$deviceTab.Controls.Add($deviceIntro)
$deviceScan=Btn $deviceTab 'Scan devices and drivers' 20 60 230
$deviceScan.Add_Click({RefreshDeviceDriverReport})
$deviceManager=Btn $deviceTab 'Open Device Manager' 270 60 210
$deviceManager.Add_Click({OpenDeviceManager})
$deviceUpdate=Btn $deviceTab 'Windows Update' 500 60 190
$deviceUpdate.Add_Click({OpenMaintenancePage 'ms-settings:windowsupdate' 'Windows Update'})
$script:deviceStatus=New-Object Windows.Forms.Label
$script:deviceStatus.Text='Not scanned yet'
$script:deviceStatus.Location='20,108';$script:deviceStatus.Size='820,42';$deviceTab.Controls.Add($script:deviceStatus)
$script:deviceOutput=New-Object Windows.Forms.TextBox
$script:deviceOutput.Multiline=$true;$script:deviceOutput.ReadOnly=$true;$script:deviceOutput.ScrollBars='Vertical'
$script:deviceOutput.Font=New-Object Drawing.Font('Consolas',9)
$script:deviceOutput.Location='20,155';$script:deviceOutput.Size='820,390'
$script:deviceOutput.Anchor='Top,Bottom,Left,Right';$deviceTab.Controls.Add($script:deviceOutput)
RefreshDeviceDriverReport
$diagnostics=Tab 'Diagnose'
$db=Btn $diagnostics 'Run diagnostics' 20 20;$db.Add_Click({Diagnose})
$eb=Btn $diagnostics 'Export JSON' 215 20 180;$eb.Add_Click({ExportReport})
$bench=Btn $diagnostics 'Run quick benchmark' 410 20 190;$bench.Add_Click({RunBenchmark})
$baseline=Btn $diagnostics 'Save baseline' 615 20 180;$baseline.Add_Click({SaveBenchmarkBaseline})
$script:benchmarkOutput=New-Object Windows.Forms.TextBox;$script:benchmarkOutput.Multiline=$true;$script:benchmarkOutput.ReadOnly=$true;$script:benchmarkOutput.ScrollBars='Vertical';$script:benchmarkOutput.Font=New-Object Drawing.Font('Consolas',9);$script:benchmarkOutput.Location='20,75';$script:benchmarkOutput.Size='820,470';$script:benchmarkOutput.Anchor='Top,Bottom,Left,Right';$diagnostics.Controls.Add($script:benchmarkOutput)
$script:logBox=New-Object Windows.Forms.TextBox;$script:logBox.Multiline=$true;$script:logBox.ReadOnly=$true;$script:logBox.ScrollBars='Vertical';$script:logBox.Location='20,585';$script:logBox.Size='880,65';$script:logBox.Anchor='Bottom,Left,Right';$f.Controls.Add($script:logBox)
$scan.Add_Click({Diagnose});$full.Add_Click({Optimize});$export.Add_Click({ExportReport})
$f.Add_FormClosing({if($script:gameMonitor){$script:gameMonitor.Stop()};if($script:liveMonitorTimer){$script:liveMonitorTimer.Stop()};if($script:gamingSessionActive){RestoreGamingSession $true};RestoreGamePriorities})
Log 'Started. No system settings changed on launch.';RefreshBackupList;RefreshStartupList;RefreshTaskList;try{RefreshPowerPlans}catch{Log "Power plan inventory unavailable: $($_.Exception.Message)"};Diagnose;[void](ScanPrivacyFeatures);$script:loadingPrivacyToggles=$true;SyncPrivacyToggles;$script:loadingPrivacyToggles=$false
[void]$f.ShowDialog()
