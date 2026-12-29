<#
Builds the game on this Windows computer into one folder:
  <Out>\Windows\       the game, ready to run
  <Out>\macOS\         the unpacked .app (Windows cannot keep its executable bits; use the zip on a Mac)
  <Out>\Distribution\  Windows, macOS and Linux ZIPs and, with -Inno, the installer

  .\Tools\build\package_local.ps1 -Out ".\build\local"

Only those three folders are replaced. Everything else in <Out> is left alone.
The official downloads come from the release workflow, which also signs and tests the macOS app on a Mac.
#>
param(
    [Parameter(Mandatory)][string]$Out,
    [string]$Godot = "$PSScriptRoot\..\..\..\tools\godot\Godot_v4.7.2-stable_win64_console.exe",
    [string]$Inno = '',
    [switch]$SkipSmoke
)
$ErrorActionPreference = 'Stop'
$name = 'SahDoMuSoolFighters'
$package = "$PSScriptRoot\package.py"
$Godot = (Resolve-Path $Godot).Path
New-Item -ItemType Directory -Force $Out | Out-Null
$Out = (Resolve-Path $Out).Path
$staging = Join-Path ([IO.Path]::GetTempPath()) ("sdms-package-" + [guid]::NewGuid().ToString('N').Substring(0, 8))

function Invoke-Package {
    & python $package @args
    if ($LASTEXITCODE -ne 0) { throw "package.py $($args[0]) failed" }
}

try {
    $version = & python $package version
    if ($LASTEXITCODE -ne 0) { throw 'version check failed' }
    New-Item -ItemType Directory "$staging\Distribution" | Out-Null
    Invoke-Package export --godot $Godot --platform windows --out "$staging\Windows"
    Invoke-Package export --godot $Godot --platform macos --out "$staging\mac"
    Invoke-Package export --godot $Godot --platform linux --out "$staging\Linux"
    if (-not $SkipSmoke) { Invoke-Package smoke --exe "$staging\Windows\$name.exe" }
    Invoke-Package zip-windows --game "$staging\Windows" --out "$staging\Distribution\$name-Windows.zip"
    Invoke-Package zip-linux --game "$staging\Linux" --out "$staging\Distribution\$name-Linux.zip"
    Move-Item "$staging\mac\$name-macOS.zip" "$staging\Distribution\"
    python -m zipfile -e "$staging\Distribution\$name-macOS.zip" "$staging\macOS"
    if ($LASTEXITCODE -ne 0) { throw 'the macOS zip could not be unpacked' }
    if ($Inno) {
        & $Inno /Qp "/DVersion=$version" "/DGameDir=$staging\Windows" "/DOutDir=$staging\Distribution" "$PSScriptRoot\installer.iss"
        if ($LASTEXITCODE -ne 0) { throw 'the installer could not be built' }
    }
    # Everything worked, so the previous build can go.
    foreach ($folder in 'Windows', 'macOS', 'Distribution') {
        if (Test-Path "$Out\$folder") { Remove-Item -Recurse -Force "$Out\$folder" }
        Copy-Item -Recurse "$staging\$folder" "$Out\$folder"
    }
    Get-ChildItem -Recurse -File "$Out\Distribution" | Select-Object Name, Length | Format-Table -AutoSize | Out-String | Write-Output
} finally {
    if (Test-Path $staging) { Remove-Item -Recurse -Force $staging }
}
