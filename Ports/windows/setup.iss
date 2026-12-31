#ifndef OutputRoot
  #error OutputRoot must be the directory of the compiled x64 targets
#endif
#ifndef OutputRoot32
  #error OutputRoot32 must be the directory of the compiled 32-bit targets
#endif
#ifndef Deps
  #error Deps must point to the verified public files
#endif
#define ComClass "Software\Classes\CLSID\{{B7DFBC79-F966-4558-B059-9BC60DA9418C}"
[Setup]
AppId={{2EB9355F-25C0-48D5-BAC8-B826DEF3175E}
AppName=随译社区版
AppVersion=0.1.0-dev
AppPublisher=SuiYi Contributors
DefaultDirName={autopf}\SuiYi Community
DefaultGroupName=随译社区版
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=admin
OutputDir={#OutputRoot}
OutputBaseFilename=SuiYi-Windows-x64-test
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
DisableProgramGroupPage=yes
UninstallDisplayIcon={app}\SuiYi.exe
ChangesEnvironment=no
CloseApplications=no
[Files]
Source: "{#OutputRoot}\SuiYi.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#OutputRoot}\Pinyin.bin"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#OutputRoot}\PhoneSegments.bin"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#OutputRoot}\SuiYiIME.dll"; DestDir: "{app}"; Flags: regserver ignoreversion restartreplace uninsrestartdelete
; For 32-bit apps. Windows shares the input profile registered above, only the COM class is separate.
Source: "{#OutputRoot32}\SuiYiIME32.dll"; DestDir: "{app}"; Flags: ignoreversion restartreplace uninsrestartdelete
Source: "..\..\LICENSE"; DestDir: "{app}\licenses"
Source: "..\..\THIRD_PARTY.md"; DestDir: "{app}\licenses"
Source: "..\..\Vendor\Librime\licenses\wanxiang-*"; DestDir: "{app}\licenses"
Source: "{#Deps}\LICENSE.MIT"; DestDir: "{app}\licenses"; DestName: "json-license.txt"
[Registry]
Root: HKLM; Subkey: "{#ComClass}"; ValueType: string; ValueData: "SuiYi Community"; Flags: uninsdeletekey
Root: HKLM; Subkey: "{#ComClass}\InprocServer32"; ValueType: string; ValueData: "{app}\SuiYiIME.dll"
Root: HKLM; Subkey: "{#ComClass}\InprocServer32"; ValueType: string; ValueName: "ThreadingModel"; ValueData: "Apartment"
Root: HKLM32; Subkey: "{#ComClass}"; ValueType: string; ValueData: "SuiYi Community"; Flags: uninsdeletekey
Root: HKLM32; Subkey: "{#ComClass}\InprocServer32"; ValueType: string; ValueData: "{app}\SuiYiIME32.dll"
Root: HKLM32; Subkey: "{#ComClass}\InprocServer32"; ValueType: string; ValueName: "ThreadingModel"; ValueData: "Apartment"
[Icons]
Name: "{group}\随译设置"; Filename: "{app}\SuiYi.exe"
Name: "{group}\卸载随译"; Filename: "{uninstallexe}"
[Run]
Filename: "{app}\SuiYi.exe"; Description: "打开随译设置"; Flags: nowait postinstall skipifsilent
