#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#define AppName "SEAS School"
#define AppPublisher "SEAS"

[Setup]
; AppId must remain unchanged across all installer releases.
AppId={{8B2F91D4-4B75-4D09-9B17-1C2B2C9D6A31}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher={#AppPublisher}
DefaultDirName={autopf}\SEAS School
DefaultGroupName=SEAS School
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
OutputDir=output
OutputBaseFilename=SEAS-School-Setup-{#AppVersion}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
UninstallDisplayName={#AppName}
CloseApplications=yes
RestartApplications=no
; Never store local DB files or user settings in {app}.

[Files]
Source: "..\..\mobile\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\SEAS School"; Filename: "{app}\seas_mobile.exe"
Name: "{autodesktop}\SEAS School"; Filename: "{app}\seas_mobile.exe"; Tasks: desktopicon

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Additional shortcuts:"
