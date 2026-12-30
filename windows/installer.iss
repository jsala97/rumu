#ifndef AppVersion
  #define AppVersion "0.2.0"
#endif

[Setup]
AppId={{8D6E4A21-7C3F-4B9E-9A1D-2F6C8E5B3A10}
AppName=Rumu
AppVersion={#AppVersion}
AppPublisher=Rumu
DefaultDirName={localappdata}\Programs\Rumu
DefaultGroupName=Rumu
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
SetupIconFile=runner\resources\app_icon.ico
UninstallDisplayIcon={app}\rumu.exe
OutputDir=..\dist
OutputBaseFilename=Rumu-{#AppVersion}-setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Rumu"; Filename: "{app}\rumu.exe"
Name: "{autodesktop}\Rumu"; Filename: "{app}\rumu.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\rumu.exe"; Description: "{cm:LaunchProgram,Rumu}"; Flags: nowait postinstall skipifsilent
