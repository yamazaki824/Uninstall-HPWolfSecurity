<# Uninstall-HPWolfSecurity-Targeted.ps1
   実名ベースで順番にアンインストール（Console を含む）
   ログ: C:\ProgramData\HPWolf\hp-wolf-uninstall.log
#>

$ErrorActionPreference = 'Continue'
$global:RebootNeeded = $false

# ===== ログ関数 =====
$logDir = 'C:\ProgramData\HPWolf'
$log    = Join-Path $logDir 'hp-wolf-uninstall.log'
if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
function Write-Log {
    param([Parameter(Mandatory)][string]$msg,[string]$level='INFO')
    ('{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),$level,$msg) |
      Tee-Object -FilePath $log -Append | Out-Null
}
function Log { param([string]$m,[string]$lvl='INFO'); Write-Log -msg $m -level $lvl }

Log "===== HP Wolf Security アンインストール開始 (Targeted) ====="

# ===== 主要サービス停止 =====
foreach($svc in 'BrEndpointSvc','BrService','BrAmSvc','SecurityUpdateService'){
  try {
    $s = Get-Service -Name $svc -ErrorAction SilentlyContinue
    if($s){
      if($s.Status -ne 'Stopped'){ Log "Stop-Service $svc"; Stop-Service $svc -Force -ErrorAction SilentlyContinue }
      Set-Service $svc -StartupType Disabled -ErrorAction SilentlyContinue
    }
  } catch { Log "Service stop error: $svc $_" 'WARN' }
}

# ===== 対象（依存少→多の順：Console も含む） =====
$exactNamesInOrder = @(
  'HP Wolf Security - Console',                           # ← これを確実に含める
  'HP Wolf Security Application Support for Chrome 138.0.7204.170',
  'HP Wolf Security Application Support for Office',
  'HP Wolf Security Application Support for Sure Sense',
  'HP Security Update Service',
  'HP Wolf Security'
)

# Console 名の表記揺れ対策（環境によりハイフン/スペース違いのことがある）
$altNames = @{
  'HP Wolf Security - Console' = @('HP Wolf Security - Console','HP Wolf Security – Console','HP Wolf Security Console')
}

# ===== レジストリ探索（HKLM/HKCU × 32/64） =====
Add-Type -AssemblyName 'System.Core' | Out-Null
$scopeCombos = @(
  @{ Hive=[Microsoft.Win32.RegistryHive]::LocalMachine; View=[Microsoft.Win32.RegistryView]::Registry64 },
  @{ Hive=[Microsoft.Win32.RegistryHive]::LocalMachine; View=[Microsoft.Win32.RegistryView]::Registry32 },
  @{ Hive=[Microsoft.Win32.RegistryHive]::CurrentUser;  View=[Microsoft.Win32.RegistryView]::Registry64 },
  @{ Hive=[Microsoft.Win32.RegistryHive]::CurrentUser;  View=[Microsoft.Win32.RegistryView]::Registry32 }
)
$uninstallRel = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'

function Find-UninstallEntryByExactName([string]$name){
  $candidates = @($name)
  if($altNames.ContainsKey($name)){ $candidates = $altNames[$name] }

  foreach($c in $scopeCombos){
    try{
      $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($c.Hive,$c.View)
      $key  = $base.OpenSubKey($uninstallRel)
      if(-not $key){ continue }
      foreach($sub in $key.GetSubKeyNames()){
        try{
          $k = $key.OpenSubKey($sub)
          $dn = $k.GetValue('DisplayName','')
          if($dn -and ($candidates -contains $dn)){
            $qus = $k.GetValue('QuietUninstallString',$null)
            $us  = if($qus){ $qus } else { $k.GetValue('UninstallString',$null) }
            if($us){ return @{ DisplayName=$dn; UninstallString=$us } }
          }
        } catch {}
      }
    } catch {}
  }
  return $null
}

function Invoke-QuietUninstall {
    param(
        [Parameter(Mandatory)] [string] $DisplayName,
        [Parameter(Mandatory)] [string] $UninstallString
    )
    try {
        $exe = ''
        $args = ''
        $guid = [regex]::Match($UninstallString,'{[0-9A-Fa-f\-]{36}}').Value

        if ($UninstallString -match '(?i)msiexec\.exe') {
            $exe = 'msiexec.exe'
            if ($guid) {
                $args = "/x $guid /qn /norestart"
            } else {
                $existing = ($UninstallString -replace '(?i).*msiexec\.exe\s*','').Trim()
                if ($existing -notmatch '(?i)(/quiet|/qn)') { $existing = "$existing /qn /norestart" }
                $args = $existing
            }
        } else {
            if ($UninstallString.StartsWith('"')) {
                $exe  = $UninstallString.Split('"')[1]
                $args = $UninstallString.Substring($UninstallString.IndexOf('"',1)+1).Trim()
            } else {
                $exe  = $UninstallString.Split(' ')[0]
                $args = $UninstallString.Substring($exe.Length).Trim()
            }
            if ($args -notmatch '(?i)(/quiet|/qn|/s|/silent|/verysilent)') { $args = ($args + ' /S').Trim() }
        }

        Write-Log "Uninstalling: $DisplayName"
        Write-Log "Command    : `"$exe`" $args"

        $p = Start-Process -FilePath $exe -ArgumentList $args -Wait -PassThru -WindowStyle Hidden
        Write-Log "ExitCode   : $($p.ExitCode)"
        if ($p.ExitCode -eq 3010 -or $p.ExitCode -eq 1641) { $global:RebootNeeded = $true }
        return 0
    } catch {
        Write-Log "アンインストール失敗: $DisplayName => $($_.Exception.Message)" 'ERROR'
        return 0
    }
}

# ===== 実行 =====
foreach($exact in $exactNamesInOrder){
  $entry = Find-UninstallEntryByExactName -name $exact
  if($entry){
    [void](Invoke-QuietUninstall -DisplayName $entry.DisplayName -UninstallString $entry.UninstallString)
    Start-Sleep -Seconds 2
  } else {
    Log "未検出: $exact" 'WARN'
  }
}

# ===== 残骸削除 =====
foreach($path in @(
  "$env:ProgramFiles\HP\HP Wolf Security",
  "$env:ProgramFiles\HP\HP Sure Click",
  "$env:ProgramFiles(x86)\HP\HP Sure Click",
  "$env:ProgramData\HP\HP Wolf Security",
  "$env:ProgramData\HP\HP Sure Click",
  "$env:ProgramData\Bromium"
)){
  try{ if(Test-Path $path){ Remove-Item $path -Recurse -Force -ErrorAction SilentlyContinue; Log "Removed: $path" } } catch { Log "Remove err: $path $_" 'WARN' }
}

Log ("===== 完了。再起動要否: " + $global:RebootNeeded + " =====")
if($global:RebootNeeded){ [Environment]::Exit(3010) } else { [Environment]::Exit(0) }
