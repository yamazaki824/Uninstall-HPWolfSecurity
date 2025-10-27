# Detect-HPWolfSecurity.ps1
# HP Wolf Security (Console 含む) が残っていれば 1 を返す、無ければ 0（=アンインストール済み）

$targets = @(
    'HP Wolf Security',
    'HP Wolf Security - Console',
    'HP Security Update Service',
    'HP Wolf Security Application Support for Sure Sense',
    'HP Wolf Security Application Support for Office',
    'HP Wolf Security Application Support for Chrome 138.0.7204.170'
)

$regPaths = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'
)

$found = @()
foreach($rp in $regPaths){
    if(Test-Path $rp){
        Get-ChildItem $rp -ErrorAction SilentlyContinue | ForEach-Object {
            $p = Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue
            if($p.DisplayName){
                foreach($t in $targets){
                    if($p.DisplayName -eq $t){ $found += $t }
                }
            }
        }
    }
}

# フォルダ存在チェック
$paths = @(
    "$env:ProgramFiles\HP\HP Wolf Security",
    "$env:ProgramData\HP\HP Wolf Security"
)
foreach($p in $paths){ if(Test-Path $p){ $found += $p } }

if($found.Count -gt 0){
    Write-Output "HP Wolf Security components detected:`n$($found -join "`n")"
    exit 1   # → インストール済（アンインストール未完）
}else{
    Write-Output "HP Wolf Security not found."
    exit 0   # → 検出なし（アンインストール済）
}
