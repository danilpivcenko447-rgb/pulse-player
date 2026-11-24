; Inno Setup 6 Script for Pulse Music Player
; Скрипт сборщика установщика Windows (x64)

#define MyAppName "Pulse"
#ifndef MyAppVersion
#define MyAppVersion "2026.11"
#endif
#define MyAppPublisher "Pulse Audio"
#define MyAppExeName "Pulse.exe"

[Setup]
AppId={{C7B839E1-8A1C-4B9F-8EE0-D2987114A2E6}}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={localappdata}\Programs\{#MyAppName}
DisableProgramGroupPage=yes
; Установка для текущего пользователя без запроса прав администратора (UAC)
PrivilegesRequired=lowest
OutputDir=..\dist
OutputBaseFilename=Pulse-Setup-x64
SetupIconFile=..\resources\icon.ico
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
ArchitecturesInstallIn64BitMode=x64
ArchitecturesAllowed=x64
UninstallDisplayIcon={app}\{#MyAppExeName}

[Languages]
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "fileassoc"; Description: "Ассоциировать аудиофайлы с Pulse (MP3, FLAC, WAV, AAC, OGG и др.)"; GroupDescription: "Файловые ассоциации:"

[Files]
; Копируем всё подготовленное содержимое из dist\Pulse
Source: "..\dist\Pulse\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\resources\icon.ico"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon; IconFilename: "{app}\resources\icon.ico"

[Registry]
; Регистрация ProgID плеера
Root: HKCU; Subkey: "Software\Classes\Pulse.AudioFile"; ValueType: string; ValueName: ""; ValueData: "Аудиофайл Pulse"; Flags: uninsdeletekey; Tasks: fileassoc
Root: HKCU; Subkey: "Software\Classes\Pulse.AudioFile\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: """{app}\resources\icon.ico"""; Flags: uninsdeletekey; Tasks: fileassoc
Root: HKCU; Subkey: "Software\Classes\Pulse.AudioFile\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#MyAppExeName}"" ""%1"""; Flags: uninsdeletekey; Tasks: fileassoc

; Ассоциация основных аудиоформатов
Root: HKCU; Subkey: "Software\Classes\.mp3"; ValueType: string; ValueData: "Pulse.AudioFile"; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKCU; Subkey: "Software\Classes\.flac"; ValueType: string; ValueData: "Pulse.AudioFile"; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKCU; Subkey: "Software\Classes\.wav"; ValueType: string; ValueData: "Pulse.AudioFile"; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKCU; Subkey: "Software\Classes\.m4a"; ValueType: string; ValueData: "Pulse.AudioFile"; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKCU; Subkey: "Software\Classes\.aac"; ValueType: string; ValueData: "Pulse.AudioFile"; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKCU; Subkey: "Software\Classes\.ogg"; ValueType: string; ValueData: "Pulse.AudioFile"; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKCU; Subkey: "Software\Classes\.opus"; ValueType: string; ValueData: "Pulse.AudioFile"; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKCU; Subkey: "Software\Classes\.wma"; ValueType: string; ValueData: "Pulse.AudioFile"; Flags: uninsdeletevalue; Tasks: fileassoc

; Контекстное меню Проводника для папок
Root: HKCU; Subkey: "Software\Classes\Directory\shell\Pulse"; ValueType: string; ValueData: "Воспроизвести в Pulse"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\Directory\shell\Pulse"; ValueType: string; ValueName: "Icon"; ValueData: """{app}\resources\icon.ico"""; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\Directory\shell\Pulse\command"; ValueType: string; ValueData: """{app}\{#MyAppExeName}"" ""%1"""; Flags: uninsdeletekey

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
