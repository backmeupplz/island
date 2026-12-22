; Private Island's Windows installer, compiled by .github/workflows/pi-windows.yml:
; iscc /DBuild=<flutter's Release folder> /DVersion=<x.y.z> installer.iss
; The helper copies itself to Program Files\island and keeps its keys there,
; through updates and an uninstall alike.
#define Name GetEnv("ISLAND_APP_NAME")

[Setup]
AppId={#GetEnv("ISLAND_APP_ID")}
AppName={#Name}
AppVersion={#Version}
AppPublisher={#Name}
AppPublisherURL=https://privateisland.app
DefaultDirName={autopf}\{#Name}
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
WizardStyle=modern
SetupIconFile={#SourcePath}\..\..\mobile\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\island.exe
Compression=lzma2
SolidCompression=yes
OutputBaseFilename=private-island-windows-x86_64

[InstallDelete]
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "{#Build}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs

[Icons]
Name: "{autoprograms}\{#Name}"; Filename: "{app}\island.exe"

[Run]
Filename: "{app}\island.exe"; Description: "{cm:LaunchProgram,{#Name}}"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "{app}\island-helper.exe"; Parameters: "uninstall"; RunOnceId: "helper"; Flags: runhidden

[Code]
procedure CurStepChanged(Step: TSetupStep);
var
  Code: Integer;
begin
  if Step <> ssPostInstall then
    exit;
  if not Exec(ExpandConstant('{app}\island-helper.exe'), 'install', '', SW_HIDE, ewWaitUntilTerminated, Code) then
    Code := -1;
  if Code <> 0 then
    RaiseException('The tunnel helper could not be installed. Restart Windows and run this installer again.');
end;
