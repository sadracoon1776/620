# CI parse validation trigger.
# UHD 620 Overdrive - initial PowerShell Windows Forms MVP
$ErrorActionPreference = 'Stop'
$Root = Join-Path $env:LOCALAPPDATA 'UHD620Overdrive'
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
  $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
  $gpu = Get-CimInstance Win32_VideoController | Where-Object Name -Match 'Intel|UHD' | Select-Object -First 1
  $os = Get-CimInstance Win32_OperatingSystem
  [pscustomobject]@{
    Computer=$env:COMPUTERNAME; Windows=$os.Caption; Version=$os.Version; Build=$os.BuildNumber
    CPU=$cpu.Name; Cores=$cpu.NumberOfCores; Threads=$cpu.NumberOfLogicalProcessors
    RAM_GB=[math]::Round($os.TotalVisibleMemorySize/1MB,1)
    GPU=if($gpu){$gpu.Name}else{'Not detected'}
    Driver=if($gpu){$gpu.DriverVersion}else{'Not detected'}
    PowerPlan=(powercfg /getactivescheme 2>$null) -join ' '
    Collected=(Get-Date).ToString('o')
  }
}
function Diagnose {
  $script:report = Inventory
  $script:diag.Text = $script:report | Format-List | Out-String
  Log 'Read-only hardware inventory completed.'
}
function ExportReport {
  $p = Join-Path $Root ("diagnostics-{0}.json" -f (Get-Date -Format yyyyMMdd-HHmmss))
  (Inventory | ConvertTo-Json -Depth 4) | Set-Content -LiteralPath $p -Encoding UTF8
  Log "Exported diagnostic report: $p"
  [Windows.Forms.MessageBox]::Show("Saved to $p",'UHD 620 Overdrive') | Out-Null
}
function SetDwordReversible([string]$path,[string]$name,[int]$value) {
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
    if([string]$data.Path -notmatch '^HKCU:\\Software\\'){
      throw 'This backup is outside the approved per-user Software registry area. Restore was blocked.'
    }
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
    @{Title='Reduce consumer content suggestions';Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager';Name='SubscribedContent-338389Enabled';Value=0}
  )
  $summary=($items | ForEach-Object {$_.Title}) -join [Environment]::NewLine
  $msg="The following reversible per-user settings will be changed:" + [Environment]::NewLine + $summary + [Environment]::NewLine + [Environment]::NewLine + 'This first release preserves Defender, Firewall, Windows Update, and essential services. Continue?'
  $answer=[Windows.Forms.MessageBox]::Show($msg,'Review full optimization',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question)
  if($answer -ne [Windows.Forms.DialogResult]::Yes){Log 'Optimization cancelled.';return}
  foreach($i in $items){SetDwordReversible $i.Path $i.Name $i.Value}
  Log 'Initial safe optimization completed; sign-out or restart may be required.'
  RefreshBackupList
  [Windows.Forms.MessageBox]::Show('Selected settings applied. Backups and logs are in ' + $Root,'UHD 620 Overdrive') | Out-Null
}
function GamePriority {
  $n=[IO.Path]::GetFileNameWithoutExtension($script:game.Text.Trim())
  if(!$n){return}
  $ps=Get-Process -Name $n -ErrorAction SilentlyContinue
  if(!$ps){[Windows.Forms.MessageBox]::Show('Process not found. Start the game first.');return}
  foreach($p in $ps){try{$old=$p.PriorityClass;$p.PriorityClass='AboveNormal';Log "Game priority $($p.ProcessName) PID $($p.Id): $old to AboveNormal"}catch{Log "Priority change failed: $($_.Exception.Message)"}}
}
$f=New-Object Windows.Forms.Form
$f.Text='UHD 620 Overdrive';$f.Size=New-Object Drawing.Size(940,690);$f.MinimumSize=New-Object Drawing.Size(820,580);$f.StartPosition='CenterScreen'
$f.BackColor=[Drawing.Color]::FromArgb(20,24,32);$f.ForeColor=[Drawing.Color]::Gainsboro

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
$privacy=Tab 'Privacy & AI'
$pt=New-Object Windows.Forms.Label;$pt.Text='Toggle optional per-user privacy and interface preferences. Windows build and hardware are informational; Recall is not supported on this UHD 620-class PC.';$pt.Location='20,12';$pt.Size='800,42';$privacy.Controls.Add($pt)
$sb=Btn $privacy 'Refresh status' 20 58 180;$sb.Add_Click({[void](ScanPrivacyFeatures);SyncPrivacyToggles;RefreshBackupList})
$script:privacyToggles=@{}
$toggleDefs=@(
  @{Key='Advertising ID';Text='Disable advertising ID';X=20;Y=108;W=240},
  @{Key='Tailored experiences';Text='Disable tailored experiences';X=280;Y=108;W=260},
  @{Key='Content suggestions';Text='Disable consumer suggestions';X=550;Y=108;W=260},
  @{Key='Widgets icon';Text='Hide Widgets taskbar icon';X=20;Y=145;W=240},
  @{Key='Copilot policy';Text='Block Copilot (policy, if supported)';X=280;Y=145;W=360}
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
$note=New-Object Windows.Forms.Label;$note.Text='Widgets control: hides/shows its taskbar icon only. Copilot policy is edition/build dependent and does not uninstall the app. Recall/NPU and Windows build are information-only.';$note.Location='20,185';$note.Size='800,42';$privacy.Controls.Add($note)
$script:featureList=New-Object Windows.Forms.ListBox;$script:featureList.Location='20,230';$script:featureList.Size='800,85';$script:featureList.Anchor='Top,Left,Right';$privacy.Controls.Add($script:featureList)
$script:backupList=New-Object Windows.Forms.ListBox;$script:backupList.Location='20,335';$script:backupList.Size='800,85';$script:backupList.Anchor='Top,Bottom,Left,Right';$privacy.Controls.Add($script:backupList)
$rb=Btn $privacy 'Restore selected backup' 20 440 220;$rb.Add_Click({RestoreSelectedBackup})
$rf=Btn $privacy 'Refresh backups' 255 440 180;$rf.Add_Click({RefreshBackupList})
$startup=Tab 'Startup'
$stIntro=New-Object Windows.Forms.Label;$stIntro.Text='Review apps configured to launch at sign-in. Disable/restore applies only to current-user Run entries; machine-wide and Startup-folder items are view-only.';$stIntro.Location='20,12';$stIntro.Size='820,42';$startup.Controls.Add($stIntro)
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

$gaming=Tab 'Gaming'
$gl=New-Object Windows.Forms.Label;$gl.Text='Running game process name (without .exe):';$gl.Location='20,25';$gl.Size='500,25';$gaming.Controls.Add($gl)
$script:game=New-Object Windows.Forms.TextBox;$script:game.Location='20,55';$script:game.Size='280,25';$gaming.Controls.Add($script:game)
$gb=Btn $gaming 'Apply temporary game priority' 20 100 240;$gb.Add_Click({GamePriority})
$gn=New-Object Windows.Forms.Label;$gn.Text='Uses AboveNormal priority only; no realtime priority, process termination, or permanent service changes.';$gn.Location='20,155';$gn.Size='780,40';$gaming.Controls.Add($gn)
$diagnostics=Tab 'Diagnose'
$db=Btn $diagnostics 'Run diagnostics' 20 20;$db.Add_Click({Diagnose})
$eb=Btn $diagnostics 'Export JSON' 215 20 180;$eb.Add_Click({ExportReport})
$script:logBox=New-Object Windows.Forms.TextBox;$script:logBox.Multiline=$true;$script:logBox.ReadOnly=$true;$script:logBox.ScrollBars='Vertical';$script:logBox.Location='20,585';$script:logBox.Size='880,65';$script:logBox.Anchor='Bottom,Left,Right';$f.Controls.Add($script:logBox)
$scan.Add_Click({Diagnose});$full.Add_Click({Optimize});$export.Add_Click({ExportReport})
Log 'Started. No system settings changed on launch.';RefreshBackupList;RefreshStartupList;RefreshTaskList;try{RefreshPowerPlans}catch{Log "Power plan inventory unavailable: $($_.Exception.Message)"};Diagnose;[void](ScanPrivacyFeatures);$script:loadingPrivacyToggles=$true;SyncPrivacyToggles;$script:loadingPrivacyToggles=$false
[void]$f.ShowDialog()
){throw 'The saved power-plan identifier is invalid; recovery was blocked.'}
    & powercfg.exe /setactive $savedGuid
    if($LASTEXITCODE -ne 0){throw "Windows rejected the restore operation (exit code $LASTEXITCODE)."}
    $verified=@(GetPowerPlanEntries|Where-Object { $_.Active -and $_.Guid -eq $savedGuid })
    if($verified.Count -ne 1){throw 'Windows did not confirm the original plan as active. The recovery file was kept.'}
    Remove-Item -LiteralPath $recovery -Force
    Log "Restored previous power plan $($data.PreviousName) ($($data.PreviousGuid))."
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
$privacy=Tab 'Privacy & AI'
$pt=New-Object Windows.Forms.Label;$pt.Text='Toggle optional per-user privacy and interface preferences. Windows build and hardware are informational; Recall is not supported on this UHD 620-class PC.';$pt.Location='20,12';$pt.Size='800,42';$privacy.Controls.Add($pt)
$sb=Btn $privacy 'Refresh status' 20 58 180;$sb.Add_Click({[void](ScanPrivacyFeatures);SyncPrivacyToggles;RefreshBackupList})
$script:privacyToggles=@{}
$toggleDefs=@(
  @{Key='Advertising ID';Text='Disable advertising ID';X=20;Y=108;W=240},
  @{Key='Tailored experiences';Text='Disable tailored experiences';X=280;Y=108;W=260},
  @{Key='Content suggestions';Text='Disable consumer suggestions';X=550;Y=108;W=260},
  @{Key='Widgets icon';Text='Hide Widgets taskbar icon';X=20;Y=145;W=240},
  @{Key='Copilot policy';Text='Block Copilot (policy, if supported)';X=280;Y=145;W=360}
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
$note=New-Object Windows.Forms.Label;$note.Text='Widgets control: hides/shows its taskbar icon only. Copilot policy is edition/build dependent and does not uninstall the app. Recall/NPU and Windows build are information-only.';$note.Location='20,185';$note.Size='800,42';$privacy.Controls.Add($note)
$script:featureList=New-Object Windows.Forms.ListBox;$script:featureList.Location='20,230';$script:featureList.Size='800,85';$script:featureList.Anchor='Top,Left,Right';$privacy.Controls.Add($script:featureList)
$script:backupList=New-Object Windows.Forms.ListBox;$script:backupList.Location='20,335';$script:backupList.Size='800,85';$script:backupList.Anchor='Top,Bottom,Left,Right';$privacy.Controls.Add($script:backupList)
$rb=Btn $privacy 'Restore selected backup' 20 440 220;$rb.Add_Click({RestoreSelectedBackup})
$rf=Btn $privacy 'Refresh backups' 255 440 180;$rf.Add_Click({RefreshBackupList})
$startup=Tab 'Startup'
$stIntro=New-Object Windows.Forms.Label;$stIntro.Text='Review apps configured to launch at sign-in. Disable/restore applies only to current-user Run entries; machine-wide and Startup-folder items are view-only.';$stIntro.Location='20,12';$stIntro.Size='820,42';$startup.Controls.Add($stIntro)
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

$gaming=Tab 'Gaming'
$gl=New-Object Windows.Forms.Label;$gl.Text='Running game process name (without .exe):';$gl.Location='20,25';$gl.Size='500,25';$gaming.Controls.Add($gl)
$script:game=New-Object Windows.Forms.TextBox;$script:game.Location='20,55';$script:game.Size='280,25';$gaming.Controls.Add($script:game)
$gb=Btn $gaming 'Apply temporary game priority' 20 100 240;$gb.Add_Click({GamePriority})
$gn=New-Object Windows.Forms.Label;$gn.Text='Uses AboveNormal priority only; no realtime priority, process termination, or permanent service changes.';$gn.Location='20,155';$gn.Size='780,40';$gaming.Controls.Add($gn)
$diagnostics=Tab 'Diagnose'
$db=Btn $diagnostics 'Run diagnostics' 20 20;$db.Add_Click({Diagnose})
$eb=Btn $diagnostics 'Export JSON' 215 20 180;$eb.Add_Click({ExportReport})
$script:logBox=New-Object Windows.Forms.TextBox;$script:logBox.Multiline=$true;$script:logBox.ReadOnly=$true;$script:logBox.ScrollBars='Vertical';$script:logBox.Location='20,585';$script:logBox.Size='880,65';$script:logBox.Anchor='Bottom,Left,Right';$f.Controls.Add($script:logBox)
$scan.Add_Click({Diagnose});$full.Add_Click({Optimize});$export.Add_Click({ExportReport})
Log 'Started. No system settings changed on launch.';RefreshBackupList;RefreshStartupList;RefreshTaskList;try{RefreshPowerPlans}catch{Log "Power plan inventory unavailable: $($_.Exception.Message)"};Diagnose;[void](ScanPrivacyFeatures);$script:loadingPrivacyToggles=$true;SyncPrivacyToggles;$script:loadingPrivacyToggles=$false
[void]$f.ShowDialog()
