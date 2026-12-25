; Trezora Windows installer (Inno Setup 6). Build it with build.ps1 in
; this folder, which makes the release build first and passes the version.
;
; Shop data is not in the program folder but in
; %APPDATA%\Trezora\Trezora, so upgrading or uninstalling never touches it.

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\build\windows\x64\runner\Release"
#endif

[Setup]
; Never change AppId: it is how Windows knows a new setup upgrades this app.
AppId={{0C938300-89F5-4DD5-AE17-50A176D55D32}
AppName=Trezora
AppVersion={#AppVersion}
AppVerName=Trezora {#AppVersion}
AppPublisher=Trezora
DefaultDirName={autopf}\Trezora
DefaultGroupName=Trezora
DisableProgramGroupPage=yes
; Shops often have no administrator at hand: install for this user unless
; whoever installs chooses all users.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir=output
OutputBaseFilename=Trezora-Setup-{#AppVersion}
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\trezora.exe
UninstallDisplayName=Trezora
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
; Closes a running Trezora before replacing its files, and opens it again.
CloseApplications=yes
RestartApplications=no
VersionInfoVersion={#AppVersion}
VersionInfoProductName=Trezora
VersionInfoDescription=Trezora setup

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
; Microsoft's C++ runtime next to the app (app-local, as Microsoft allows),
; so it runs on a fresh PC without an administrator. build.ps1 copies them
; from Visual Studio's redistributable folder.
Source: "runtime\*.dll"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\Trezora"; Filename: "{app}\trezora.exe"
Name: "{autodesktop}\Trezora"; Filename: "{app}\trezora.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\trezora.exe"; Description: "{cm:LaunchProgram,Trezora}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; Only what the program itself left in its folder; shop data stays.
Type: filesandordirs; Name: "{app}\data"
