; Inno Setup script for the ChemTrace Windows installer.
; Built by .github/workflows/build-windows.yml.

#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif
; Two installers come from this script:
;   ChemTrace     (the default): everyday app, no lab setup, no IT console.
;   ChemTrace IT  (/DItApp): adds the lab setup and the IT console.
; They install side by side and use the same data on a computer.
#ifdef ItApp
  #define MyAppName "ChemTrace IT"
  #define MyAppId "{{0E2F7B61-8C44-4B7E-A1D2-5C3E9F4B2D17}"
  #define MyOutName "ChemTrace-IT-Setup"
  #define MySource "..\..\build\it\*"
#else
  #define MyAppName "ChemTrace"
  #define MyAppId "{{6B0C2E4A-3F57-4F0E-9E59-6E2B1C7D9A31}"
  #define MyOutName "ChemTrace-Setup"
  #define MySource "..\..\build\windows\x64\runner\Release\*"
#endif
#define MyAppExe "chemtrace.exe"

[Setup]
AppId={#MyAppId}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher=ChemTrace
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
OutputDir=..\..\dist
OutputBaseFilename={#MyOutName}-{#MyAppVersion}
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
Source: "{#MySource}"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExe}"; Description: "Open {#MyAppName} now"; Flags: nowait postinstall skipifsilent
