; Instalador do Windows. Compile antes com: flutter build windows --release
; ISCC windows\installer\netme.iss /DVersion=1.6.0 /DRuntime="pasta Microsoft.VC143.CRT x64"
; Sai em dist\. O motor de vídeo (mpv) é GPL: não publique o resultado sem cumprir a licença.
#ifndef Version
  #error Informe a versão com /DVersion=
#endif
#define Build "..\..\build\windows\x64\runner\Release"

[Setup]
AppId={{7A0C4B1E-5D0B-4C52-9A3B-6E1F2D8C9A41}
AppName=NetMe
AppVersion={#Version}
AppPublisher=NetMe
VersionInfoVersion={#Version}
; Só para o usuário atual: não pede senha de administrador.
PrivilegesRequired=lowest
DefaultDirName={autopf}\NetMe
DisableProgramGroupPage=yes
DisableDirPage=auto
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\netme.exe
UninstallDisplayName=NetMe
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
OutputDir=..\..\dist
OutputBaseFilename=NetMe-Instalador
; O próprio instalador fecha o app, que pode estar só na bandeja.
CloseApplications=no

[Languages]
Name: "pt"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "es"; MessagesFile: "compiler:Languages\Spanish.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; Flags: unchecked

[InstallDelete]
; Restos de uma versão anterior.
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "{#Build}\*"; DestDir: "{app}"; Excludes: "*.lib"; Flags: ignoreversion recursesubdirs createallsubdirs
#ifdef Runtime
; Para funcionar também em um Windows sem o Visual C++.
Source: "{#Runtime}\msvcp140.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Runtime}\vcruntime140.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Runtime}\vcruntime140_1.dll"; DestDir: "{app}"; Flags: ignoreversion
#endif

[Icons]
Name: "{autoprograms}\NetMe"; Filename: "{app}\netme.exe"
Name: "{autodesktop}\NetMe"; Filename: "{app}\netme.exe"; Tasks: desktopicon

[Registry]
; "Abrir com o Windows" é ligado dentro do app; ao desinstalar, sai junto.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "NetMe"; Flags: uninsdeletevalue dontcreatekey

[Run]
Filename: "{app}\netme.exe"; Description: "{cm:LaunchProgram,NetMe}"; Flags: nowait postinstall skipifsilent

[Code]
procedure CloseApp;
var
  Code: Integer;
begin
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM netme.exe', '', SW_HIDE, ewWaitUntilTerminated, Code);
  Sleep(500);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  CloseApp;
  Result := '';
end;

procedure CurUninstallStepChanged(Step: TUninstallStep);
begin
  if Step = usUninstall then CloseApp;
end;
