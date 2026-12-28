; Windows installer, built with Inno Setup 7. Per user, no administrator rights.
; ISCC.exe /DVersion=1.0.0 /DGameDir=<exported game folder> /DOutDir=<folder> Tools\build\installer.iss
; AppId must never change. Scripts/update/installer.gd uses the same value.
#ifndef Version
  #error Version is not defined
#endif

[Setup]
AppId={{7E0B5C0B-54B7-4C2C-9E1E-6B0C7C0F5A11}
AppName=Sah Do Mu Sool: FIGHTERS
AppVersion={#Version}
AppVerName=Sah Do Mu Sool: FIGHTERS
AppPublisher=SwashX-dev
AppPublisherURL=https://github.com/SwashX-dev/Sah-Do-Mu-Sool-FIGHTERS-Source-
VersionInfoVersion={#Version}
DefaultDirName={localappdata}\Programs\Sah Do Mu Sool FIGHTERS
DefaultGroupName=Sah Do Mu Sool FIGHTERS
DisableProgramGroupPage=yes
DisableWelcomePage=no
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir={#OutDir}
OutputBaseFilename=SahDoMuSoolFighters-Setup
SetupIconFile=..\..\Source\Assets\Branding\app_icon.ico
UninstallDisplayIcon={app}\SahDoMuSoolFighters.exe
UninstallDisplayName=Sah Do Mu Sool: FIGHTERS
Compression=lzma2/max
SolidCompression=yes
; Two blocks at once, each uses two processor cores
LZMANumBlockThreads=2
WizardStyle=modern
CloseApplications=yes

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"

[InstallDelete]
; Left over from an update that was cut off
Type: filesandordirs; Name: "{app}\.sdms-update"

[Files]
Source: "{#GameDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{userprograms}\Sah Do Mu Sool FIGHTERS"; Filename: "{app}\SahDoMuSoolFighters.exe"
Name: "{userdesktop}\Sah Do Mu Sool FIGHTERS"; Filename: "{app}\SahDoMuSoolFighters.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\SahDoMuSoolFighters.exe"; Description: "Play now"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; Files that an in-game update may have added. Saves are in %APPDATA%\SahDoMuSoolFighters and are kept.
Type: filesandordirs; Name: "{app}\.sdms-update"
Type: files; Name: "{app}\SahDoMuSoolFighters.pck"
Type: files; Name: "{app}\*.dll"
Type: filesandordirs; Name: "{app}\Licenses"
