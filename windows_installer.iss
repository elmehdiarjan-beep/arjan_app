[Setup]
AppName=أرجان للتدبير المدرسي
AppVersion=1.2.4
AppPublisher=ARJAN
DefaultDirName={autopf}\ArjanAdminERP
DefaultGroupName=أرجان للتدبير المدرسي
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
OutputDir=.
OutputBaseFilename=Arjan_Admin_ERP_Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=force
CloseApplicationsFilter=*.exe
RestartApplications=yes
AppMutex=ArjanAdminErpMutex

[Languages]
Name: "arabic"; MessagesFile: "compiler:Languages\Arabic.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\أرجان للتدبير المدرسي"; Filename: "{app}\arjan_app.exe"
Name: "{autodesktop}\أرجان للتدبير المدرسي"; Filename: "{app}\arjan_app.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\data\flutter_assets\assets\vc_redist.x64.exe"; Parameters: "/install /quiet /norestart"; StatusMsg: "تثبيت مكتبات النظام..."; Flags: waituntilterminated skipifdoesntexist
Filename: "{app}\arjan_app.exe"; Description: "تشغيل التطبيق الآن"; Flags: nowait postinstall
