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

[InstallDelete]
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "{#Build}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs

[Icons]
Name: "{autoprograms}\{#Name}"; Filename: "{app}\island.exe"

[Run]
Filename: "{app}\island.exe"; Description: "{cm:LaunchProgram,{#Name}}"; Flags: nowait postinstall skipifsilent; Check: HelperInstalled

[UninstallRun]
Filename: "{app}\island-helper.exe"; Parameters: "uninstall"; RunOnceId: "helper"; Flags: runhidden

[Code]
var
  Failed: Boolean;

function HelperInstalled: Boolean;
begin
  Result := not Failed;
end;

procedure CurStepChanged(Step: TSetupStep);
var
  Code: Integer;
begin
  if Step <> ssPostInstall then
    exit;
  Failed := not Exec(ExpandConstant('{app}\island-helper.exe'), 'install', '', SW_HIDE, ewWaitUntilTerminated, Code) or (Code <> 0);
  if Failed then
    SuppressibleMsgBox('The tunnel helper could not be installed. Restart Windows and run this installer again.', mbCriticalError, MB_OK, IDOK);
end;

function GetCustomSetupExitCode: Integer;
begin
  Result := Ord(Failed);
end;

// The app's own mutex. An open app would keep its files and lose its helper.
function InitializeUninstall: Boolean;
begin
  Result := True;
  while Result and CheckForMutexes('{#GetEnv("ISLAND_APP_ID")}') do
    Result := SuppressibleMsgBox('Close {#Name} first, then press OK.', mbInformation, MB_OKCANCEL, IDCANCEL) = IDOK;
end;
