; Inno Setup script for the dampchat Windows installer.
;
; Built by .github/workflows/build-windows.yml after `flutter build windows`:
;   iscc /DAppVersion=1.2.3 /DBuildNumber=456789 /DSourceDir=<Release dir>
;        /DOutputName=dampchat-v1.2.3-build.456789-windows-x64-setup
;        windows\installer\dampchat.iss
;
; Installs per user (no admin prompt) into %LOCALAPPDATA%\Programs\dampchat,
; so the app can update itself: it downloads a newer setup and runs it with
; /VERYSILENT, which closes the app, replaces the files and starts it again.
; Chats, keys and settings live elsewhere (%APPDATA%, HKCU\Software\dampchat)
; and are kept across updates and uninstalls.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef BuildNumber
  #define BuildNumber "0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif
#ifndef OutputName
  #define OutputName "dampchat-setup"
#endif

[Setup]
; Never change AppId: Windows uses it to match updates to the installed app.
AppId={{6F1C2D7A-4E1B-4B8F-9C3D-2A5E7B9D0C41}
AppName=dampchat
AppVersion={#AppVersion} (build {#BuildNumber})
AppVerName=dampchat {#AppVersion}
VersionInfoVersion={#AppVersion}
AppPublisher=dampchat
AppPublisherURL=https://github.com/mitchhymel/dampchat
DefaultDirName={localappdata}\Programs\dampchat
DefaultGroupName=dampchat
DisableProgramGroupPage=yes
DisableDirPage=yes
DisableReadyPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\..\dist
OutputBaseFilename={#OutputName}
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\dampchat.exe
UninstallDisplayName=dampchat
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
; Close a running dampchat before replacing its files (updates do this
; themselves first; this covers a manual reinstall).
CloseApplications=force
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[InstallDelete]
; Files from an older version that the new one no longer ships.
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\dampchat"; Filename: "{app}\dampchat.exe"
Name: "{autodesktop}\dampchat"; Filename: "{app}\dampchat.exe"; Tasks: desktopicon

[Registry]
; Written by the app on each start (so clicking a notification can start
; it); removed with it.
Root: HKCU; Subkey: "Software\Classes\CLSID\{{9b9a8efd-09e4-4aa7-84a5-4cfe51801d67}"; Flags: dontcreatekey uninsdeletekey

[Run]
; Shown as a "Launch dampchat" checkbox after a manual install. With
; /VERYSILENT (an in-app update) it runs straight away, reopening the app.
Filename: "{app}\dampchat.exe"; Description: "{cm:LaunchProgram,dampchat}"; Flags: nowait postinstall
