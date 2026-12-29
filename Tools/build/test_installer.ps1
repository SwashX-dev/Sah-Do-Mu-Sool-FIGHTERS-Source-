# Installs the game silently into a temporary folder, launches it, uninstalls it and checks what is left.
# -SkipSmoke leaves out the launch (for packaging checks while the game itself is unfinished).
param([Parameter(Mandatory)][string]$Setup, [switch]$SkipSmoke)
$ErrorActionPreference = 'Stop'
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{7E0B5C0B-54B7-4C2C-9E1E-6B0C7C0F5A11}_is1'
if (Test-Path $key) { throw 'The game is already installed for this user. Not touching that installation.' }
$folder = Join-Path ([IO.Path]::GetTempPath()) ("sdms install test " + [guid]::NewGuid().ToString('N').Substring(0, 8))
$p = Start-Process -WindowStyle Hidden -Wait -PassThru $Setup "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /TASKS="""" /DIR=""$folder"""
if ($p.ExitCode -ne 0) { throw "setup ended with code $($p.ExitCode)" }
$exe = Join-Path $folder 'SahDoMuSoolFighters.exe'
$link = Join-Path ([Environment]::GetFolderPath('Programs')) 'Sah Do Mu Sool FIGHTERS.lnk'
try {
    if (-not (Test-Path $exe)) { throw 'the game was not installed' }
    if (-not (Test-Path $link)) { throw 'the start menu shortcut is missing' }
    if (-not (Test-Path $key)) { throw 'the uninstall entry is missing' }
    Write-Output "installed version $((Get-ItemProperty $key).DisplayVersion)"
    if (-not $SkipSmoke) {
        python "$PSScriptRoot\package.py" smoke --exe $exe --arch x86_64
        if ($LASTEXITCODE -ne 0) { throw 'the installed game failed its self-check' }
    }
} finally {
    Start-Process -WindowStyle Hidden -Wait (Join-Path $folder 'unins000.exe') '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART'
    for ($i = 0; $i -lt 20 -and (Test-Path $exe); $i++) { Start-Sleep -Milliseconds 500 }
}
if ((Test-Path $exe) -or (Test-Path $link) -or (Test-Path $key)) { throw 'the uninstaller left the game behind' }
Write-Output 'PASS install, launch, uninstall'
