; NEONBELL Windows installer (Inno Setup 6).
; Per-user install: no admin prompt, installs to
; %LOCALAPPDATA%\Programs\NEONBELL, adds Start Menu + Desktop
; shortcuts and an entry in Windows Settings > Installed apps
; (with uninstaller). The portable zip is still published too.
;
; CI passes the version and bundle location, e.g.:
;   iscc /DMyAppVersion=1.1.0 /DSourceDir=..\..\build\windows\x64\runner\Release neonbell.iss
; Defaults below allow compiling locally after `flutter build windows`.

#ifndef MyAppVersion
  #define MyAppVersion "1.1.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif

#define MyAppName "NEONBELL"
#define MyAppPublisher "Madhusanka"
#define MyAppURL "https://github.com/thisaraMadhusanka/neonbell"
#define MyAppExeName "NEONBELL.exe"

[Setup]
; Keep this AppId stable forever so upgrades replace the old install.
AppId={{450A8732-9FD8-4A27-9A38-40696CEA8C31}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} v{#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}/issues
AppUpdatesURL={#MyAppURL}/releases
VersionInfoVersion={#MyAppVersion}
DefaultDirName={localappdata}\Programs\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
LicenseFile=..\..\LICENSE
OutputDir=..\..
OutputBaseFilename=NEONBELL-windows-setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
