; Inno Setup script for the ChemTrace Windows installer.
; Built by .github/workflows/build-windows.yml.

#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif
#define MyAppName "ChemTrace"
#define MyAppExe "chemtrace.exe"

[Setup]
AppId={{6B0C2E4A-3F57-4F0E-9E59-6E2B1C7D9A31}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher=Dr Farooq Warsi Physical Lab, GSCWU
DefaultDirName={autopf}\ChemTrace
DefaultGroupName=ChemTrace
DisableProgramGroupPage=yes
OutputDir=..\..\dist
OutputBaseFilename=ChemTrace-Setup-{#MyAppVersion}
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExe}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; Installs for the current user, so no administrator password is needed.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Shortcuts:"

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\ChemTrace"; Filename: "{app}\{#MyAppExe}"
Name: "{autodesktop}\ChemTrace"; Filename: "{app}\{#MyAppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExe}"; Description: "Open ChemTrace now"; Flags: nowait postinstall skipifsilent
