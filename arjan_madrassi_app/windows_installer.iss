#ifndef AppVersion
  #define AppVersion "2.1.0"
#endif
#ifndef OutputBaseFilename
  #define OutputBaseFilename "arjan_madrassi_app_Setup"
#endif

[Setup]
AppId={{8F4C9D2A-7B1E-4C3A-9D5E-1A2B3C4D5E02}
AppName=التدبير المدرسي
AppVersion={#AppVersion}
AppPublisher=ARJAN
DefaultDirName={autopf}\ArjanMadrassiApp
DefaultGroupName=التدبير المدرسي
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
PrivilegesRequired=lowest
OutputDir=.
OutputBaseFilename={#OutputBaseFilename}
SetupIconFile=windows\runner\resources\app_icon.ico
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=force
CloseApplicationsFilter=*.exe
RestartApplications=no
AppMutex=ArjanMadrassiAppMutex

[Languages]
Name: "arabic"; MessagesFile: "compiler:Languages\Arabic.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\التدبير المدرسي"; Filename: "{app}\arjan_app.exe"
Name: "{autodesktop}\التدبير المدرسي"; Filename: "{app}\arjan_app.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\arjan_app.exe"; Description: "تشغيل التطبيق الآن"; Flags: nowait postinstall skipifsilent


[InstallDelete]
Type: files; Name: "{autodesktop}\التدبير المدرسي - ARJAN.lnk"
Type: files; Name: "{userdesktop}\التدبير المدرسي - ARJAN.lnk"
