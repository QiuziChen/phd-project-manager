; Compiled by package.ps1. AppId stays fixed across upgrades.
[Setup]
AppId={{702981EE-EE3A-479D-B9A0-DF6D8E1DCE9F}
AppName=PhD Project Manager
AppVersion={#AppVersion}
VersionInfoVersion={#AppVersion}.0
AppPublisher=PhD Project Manager
DefaultDirName={localappdata}\Programs\PhDProjectManager
DefaultGroupName=PhD Project Manager
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
MinVersion=10.0.22000
#if RuntimeId == "win-arm64"
ArchitecturesAllowed=arm64
ArchitecturesInstallIn64BitMode=arm64
#elif RuntimeId == "win-x64"
ArchitecturesAllowed=x64compatible and not arm64
ArchitecturesInstallIn64BitMode=x64compatible
#else
#error Unsupported Windows runtime identifier
#endif
Compression=lzma2/fast
SolidCompression=yes
SetupIconFile=..\App\App.ico
UninstallDisplayIcon={app}\PhDProjectManager.exe
OutputDir={#OutputPath}
OutputBaseFilename=PhDProjectManager-{#AppVersion}-{#RuntimeId}-Setup
WizardStyle=modern
CloseApplications=yes
RestartApplications=no
#ifdef SigningTool
SignTool={#SigningTool}
SignedUninstaller=yes
#endif

[Files]
#ifdef SigningTool
Source: "{#PublishDir}\PhDProjectManager.exe"; DestDir: "{app}"; Flags: ignoreversion sign
Source: "{#PublishDir}\*"; Excludes: "PhDProjectManager.exe"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
#else
Source: "{#PublishDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
#endif

[Icons]
Name: "{userprograms}\PhD Project Manager"; Filename: "{app}\PhDProjectManager.exe"

[Run]
Filename: "{app}\PhDProjectManager.exe"; Description: "{cm:LaunchProgram,PhD Project Manager}"; Flags: postinstall nowait skipifsilent
