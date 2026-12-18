#ifndef AppVersion
  #define AppVersion "1.2.9.1"
#endif
#ifndef ReleaseDir
  #define ReleaseDir "..\build\windows\x64\runner\Release"
#endif
#ifndef OutputDir
  #define OutputDir "..\build\installer"
#endif
#ifndef IconFile
  #define IconFile "..\windows\runner\resources\app_icon.ico"
#endif

[Setup]
AppId={{8E1F6A2D-4B7C-4F3A-9D2E-6C1B8A5F7E90}
AppName=Latch
AppVersion={#AppVersion}
AppVerName=Latch {#AppVersion}
UninstallDisplayName=Latch
AppPublisher=zavier
AppPublisherURL=https://latchapp.top
AppSupportURL=https://github.com/lincux0/latch
AppUpdatesURL=https://latchapp.top
DefaultDirName={localappdata}\Programs\Latch
DefaultGroupName=Latch
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir={#OutputDir}
OutputBaseFilename=Latch-Setup-x64
SetupIconFile={#IconFile}
UninstallDisplayIcon={app}\latch.exe
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes
RestartApplications=no
SetupLogging=yes
UsePreviousAppDir=yes
UsePreviousGroup=yes
VersionInfoVersion={#AppVersion}
VersionInfoProductName=Latch
VersionInfoProductVersion={#AppVersion}
VersionInfoDescription=Latch Setup
VersionInfoCompany=zavier
VersionInfoCopyright=Copyright (C) 2026 zavier

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "chinesesimplified"; MessagesFile: "compiler:Languages\ChineseSimplified.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{userprograms}\Latch"; Filename: "{app}\latch.exe"; WorkingDir: "{app}"
Name: "{userdesktop}\Latch"; Filename: "{app}\latch.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\latch.exe"; Description: "{cm:LaunchProgram,Latch}"; Flags: nowait postinstall skipifsilent

[Code]
function InitializeUninstall(): Boolean;
begin
  if not UninstallSilent then
    MsgBox('卸载将移除 Latch 程序与快捷方式，但会保留 Windows 受保护存储中的主机凭证与应用设置，便于重新安装后继续使用。', mbInformation, MB_OK);
  Result := True;
end.
