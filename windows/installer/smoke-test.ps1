# Run from PowerShell 7 on a disposable GitHub-hosted Windows runner.
[CmdletBinding()]
param (
    [Parameter(Mandatory)] [string] $Installer,
    [Parameter(Mandatory)] [string] $Version,
    [string] $PreviousInstaller
)

$ErrorActionPreference = 'Stop'
if (!$IsWindows -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted') {
    throw 'Run the installer smoke test on a disposable GitHub-hosted Windows runner.'
}

$interactiveDesktop = [Environment]::UserInteractive -and [Diagnostics.Process]::GetCurrentProcess().SessionId -ne 0
if (!$interactiveDesktop) {
    Write-Host 'Non-interactive runner. Checking launch, database initialization and retained settings. UI Automation requires an interactive desktop.'
}
$programDirectory = Join-Path $env:LOCALAPPDATA 'Programs\PhDProjectManager'
$dataDirectory = Join-Path $env:LOCALAPPDATA 'PhDProjectManager'
$exe = Join-Path $programDirectory 'PhDProjectManager.exe'
$database = Join-Path $dataDirectory 'data.db'
if ((Test-Path $programDirectory) -or (Test-Path $dataDirectory)) {
    throw 'An installation or user data already exists on the runner.'
}

function Invoke-Setup([string] $file, [switch] $wizard) {
    $file = (Resolve-Path -LiteralPath $file).Path
    $log = Join-Path $env:RUNNER_TEMP ("PhDProjectManager-{0}.log" -f [Guid]::NewGuid().ToString('N'))
    $argsList = @(('/LOG="{0}"' -f $log))
    if (!$wizard) { $argsList += @('/VERYSILENT', '/SP-', '/SUPPRESSMSGBOXES', '/NORESTART') }
    $result = Start-Process -FilePath $file -ArgumentList $argsList -PassThru
    try {
        if ($wizard) { & (Join-Path $PSScriptRoot 'test-setup-wizard.ps1') -SetupProcessId $result.Id }
        if (!$result.WaitForExit(120000)) {
            $result.Kill($true)
            throw "Installer timed out: $file"
        }
        if ($result.ExitCode -ne 0) { throw "Installer returned $($result.ExitCode): $file" }
    }
    catch {
        if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log -Tail 35 | Write-Host }
        throw
    }
    finally { $result.Dispose() }
}

function Select-ChineseInWindow([long] $handle) {
    $client = [Diagnostics.ProcessStartInfo]::new('powershell.exe')
    $client.UseShellExecute = $false
    foreach ($arg in @('-NoProfile', '-NonInteractive', '-File', (Join-Path $PSScriptRoot 'select-test-language.ps1'),
                       '-WindowHandle', $handle.ToString(), '-LanguageName', '简体中文')) {
        $client.ArgumentList.Add($arg)
    }
    $test = [Diagnostics.Process]::Start($client)
    try {
        if (!$test.WaitForExit(45000)) {
            $test.Kill($true)
            throw 'Windows UI Automation timed out while selecting the language.'
        }
        if ($test.ExitCode -ne 0) { throw 'Could not select Simplified Chinese in the language picker.' }
    }
    finally { $test.Dispose() }
}

function Test-AppLaunch([string] $expectedTitle, [switch] $selectChinese, [switch] $fromWizard) {
    if ($fromWizard) {
        $deadline = [DateTime]::UtcNow.AddSeconds(30)
        do {
            Start-Sleep -Milliseconds 250
            $app = Get-Process -Name PhDProjectManager -ErrorAction SilentlyContinue |
                Where-Object Path -eq $exe | Select-Object -First 1
        } until ($app -or [DateTime]::UtcNow -ge $deadline)
        if (!$app) { throw 'The Finish button did not launch the installed application.' }
        Write-Host 'Verified startup from the installer Finish button.'
    } else {
        $app = Start-Process -FilePath $exe -PassThru
    }
    try {
        $timeout = [DateTime]::UtcNow.AddSeconds(45)
        do {
            $app.Refresh()
            if ($app.HasExited) { throw "Application exited at startup: $($app.ExitCode)" }
            if (!$interactiveDesktop -and (Test-Path $database) -and !$app.WaitForExit(1500)) { return }
            if ($interactiveDesktop -and $app.MainWindowHandle -ne [IntPtr]::Zero -and (Test-Path $database)) {
                if ($selectChinese) {
                    Select-ChineseInWindow $app.MainWindowHandle.ToInt64()
                    Write-Host 'Selected Simplified Chinese in application settings.'
                    $selectChinese = $false
                }
                elseif (!$expectedTitle -or $app.MainWindowTitle -eq $expectedTitle) { return }
            }
            Start-Sleep -Milliseconds 250
        } while ([DateTime]::UtcNow -lt $timeout)
        throw 'Application did not show its main window and create its data store.'
    }
    finally {
        if (!$app.HasExited) {
            $null = $app.CloseMainWindow()
            # Closing the WPF window can leave the process in the system tray.
            if (!$app.WaitForExit(3000)) {
                $app.Kill()
                $app.WaitForExit()
            }
        }
        $app.Dispose()
    }
}

function Test-Database([ValidateSet('seed', 'verify')] [string] $action) {
    $mode = if ($interactiveDesktop) { 'UI' } else { 'headless' }
    @'
import sqlite3, sys
from pathlib import Path
path, action, mode = sys.argv[1:]
if not Path(path).is_file():
    sys.exit("Application data.db is missing")
with sqlite3.connect(Path(path).as_uri() + "?mode=rw", uri=True) as db:
    title = "Installer smoke test (retained project)"
    if action == "seed":
        db.execute("INSERT INTO projects(title, abbreviation) VALUES (?, ?)", (title, "CI"))
        if mode == "headless":
            db.execute("INSERT INTO settings(key,value) VALUES ('language','zh-Hans') "
                       "ON CONFLICT(key) DO UPDATE SET value=excluded.value")
    language = db.execute("SELECT value FROM settings WHERE key='language'").fetchone()
    if language != ("zh-Hans",):
        sys.exit("The Simplified Chinese setting was not persisted")
    count = db.execute("SELECT count(*) FROM projects WHERE title=? AND abbreviation='CI'", (title,)).fetchone()[0]
    if count != 1 or db.execute("PRAGMA integrity_check").fetchone()[0] != "ok":
        sys.exit("Persisted project or database integrity check failed")
'@ | python - $database $action $mode
    if ($LASTEXITCODE -ne 0) { throw "Database check failed: $action" }
}

$firstInstaller = if ($PreviousInstaller) { $PreviousInstaller } else { $Installer }
Invoke-Setup $firstInstaller -wizard:$interactiveDesktop
Test-AppLaunch -expectedTitle '博士项目管理' -selectChinese -fromWizard:$interactiveDesktop
Test-Database seed

Invoke-Setup $Installer
Test-AppLaunch '博士项目管理'
Test-Database verify

$uninstallers = @(Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' |
    Where-Object { $_.InstallLocation -and ($_.InstallLocation.TrimEnd('\') -eq $programDirectory) })
if ($uninstallers.Count -ne 1 -or $uninstallers[0].DisplayVersion -ne $Version) {
    throw "Expected a single per-user installation with version $Version."
}

$uninstall = $uninstallers[0].UninstallString.Trim('"')
$shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'PhD Project Manager.lnk'
if (!(Test-Path -LiteralPath $shortcut) -or (New-Object -ComObject WScript.Shell).CreateShortcut($shortcut).TargetPath -ne $exe) {
    throw 'The current-user Start menu shortcut is missing or points to the wrong application.'
}
$installerSignature = Get-AuthenticodeSignature -LiteralPath $Installer
if ($installerSignature.Status -ne 'NotSigned') {
    foreach ($file in @($Installer, $exe, $uninstall)) {
        $signature = Get-AuthenticodeSignature -LiteralPath $file
        if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Thumbprint -ne $installerSignature.SignerCertificate.Thumbprint) {
            throw "Invalid or unexpected Authenticode signature: $file"
        }
    }
}
Invoke-Setup $uninstall
$timeout = [DateTime]::UtcNow.AddSeconds(30)
while ((Test-Path $exe) -and [DateTime]::UtcNow -lt $timeout) { Start-Sleep -Milliseconds 250 }
if ((Test-Path $exe) -or (Test-Path -LiteralPath $shortcut)) { throw 'Uninstall left the executable or Start menu shortcut behind.' }
Test-Database verify
Write-Host "Installation, launch, in-place replacement, uninstall and retained project checks passed for $Version."
