#Requires -Version 7.2
[CmdletBinding()]
param (
    [Parameter(Mandatory)] [ValidatePattern('^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$')] [string] $Version,
    [Parameter(Mandatory)] [ValidateSet('win-x64', 'win-arm64')] [string] $RuntimeId,
    [string] $OutputPath = (Join-Path $PSScriptRoot '../../artifacts/release')
)

$ErrorActionPreference = 'Stop'
if (!$IsWindows) { throw 'Windows is required to compile the Inno Setup installer.' }
foreach ($component in $Version.Split('.')) {
    if ([decimal]$component -gt 65535) { throw 'Windows file version components must fit in 16 bits.' }
}

$compiler = (Get-Command ISCC.exe -ErrorAction SilentlyContinue | Select-Object -First 1).Source
if (!$compiler) {
    $compiler = @(
        (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe')
        (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe')
    ) | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
}
if (!$compiler) { throw 'Install Inno Setup 6.3 or later, or add ISCC.exe to PATH.' }

$project = Join-Path $PSScriptRoot '../App/PhDProjectManager.csproj'
$destination = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
$stage = Join-Path ([IO.Path]::GetTempPath()) ('PhDPackage-' + [Guid]::NewGuid().ToString('N'))
$publish = Join-Path $stage 'publish'
$bundle = Join-Path $stage 'installer'
$null = New-Item -ItemType Directory -Path $stage
$certificate = $null
$store = $null
$encodedCertificate = $env:WINDOWS_CERTIFICATE_BASE64
$password = $env:WINDOWS_CERTIFICATE_PASSWORD
try {
    if ([bool]$encodedCertificate -ne [bool]$password) {
        throw 'Set both WINDOWS_CERTIFICATE_BASE64 and WINDOWS_CERTIFICATE_PASSWORD for signing.'
    }
    # Build tools only receive the temporary signing-store name and public thumbprint.
    Remove-Item Env:\WINDOWS_CERTIFICATE_BASE64, Env:\WINDOWS_CERTIFICATE_PASSWORD -ErrorAction SilentlyContinue
    $signingOptions = @()
    if ($encodedCertificate) {
        $signTool = (Get-Command signtool.exe -ErrorAction SilentlyContinue | Select-Object -First 1).Source
        if (!$signTool) {
            $kits = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
            $hostArch = [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString().ToLowerInvariant()
            $signTool = (Get-ChildItem "$kits\10.*\$hostArch\signtool.exe" -ErrorAction SilentlyContinue |
                Sort-Object { [version]$_.Directory.Parent.Name } -Descending | Select-Object -First 1).FullName
        }
        if (!$signTool) { throw 'Signing requires signtool.exe from the Windows SDK.' }

        $certificate = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new(
            [Convert]::FromBase64String($encodedCertificate), $password,
            [System.Security.Cryptography.X509Certificates.X509KeyStorageFlags]::UserKeySet)
        if (!$certificate.HasPrivateKey) { throw 'The signing PFX must include its private key.' }
        # Keep the temporary key alive until SignTool has finished. Use an isolated current-user store.
        $storeName = 'PhDPackage-' + [Guid]::NewGuid().ToString('N')
        $store = [System.Security.Cryptography.X509Certificates.X509Store]::new($storeName, 'CurrentUser')
        $store.Open('ReadWrite')
        $store.Add($certificate)
        $signCommand = '/Srelease=$q{0}$q sign /fd SHA256 /tr http://timestamp.digicert.com /td SHA256 /s {1} /sha1 {2} $f' -f
            $signTool, $storeName, $certificate.Thumbprint
        $signingOptions = @('/DSigningTool=release', $signCommand)
    }

    & dotnet publish $project -c Release -r $RuntimeId --self-contained true "-p:Version=$Version" -o $publish
    if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed with exit code $LASTEXITCODE." }
    $appExe = Join-Path $publish 'PhDProjectManager.exe'
    $pe = [System.Reflection.PortableExecutable.PEReader]::new([IO.File]::OpenRead($appExe))
    try {
        $expectedMachine = if ($RuntimeId -eq 'win-arm64') { 'Arm64' } else { 'Amd64' }
        if ($pe.PEHeaders.CoffHeader.Machine.ToString() -ne $expectedMachine) {
            throw "Published application architecture does not match $RuntimeId."
        }
    }
    finally { $pe.Dispose() }

    & $compiler "/DAppVersion=$Version" "/DRuntimeId=$RuntimeId" "/DPublishDir=$publish" "/DOutputPath=$bundle" @signingOptions (Join-Path $PSScriptRoot 'setup.iss')
    if ($LASTEXITCODE -ne 0) { throw "ISCC failed with exit code $LASTEXITCODE." }

    $name = "PhDProjectManager-$Version-$RuntimeId-Setup.exe"
    $installer = Join-Path $bundle $name
    if (!(Test-Path -LiteralPath $installer -PathType Leaf)) { throw "Missing installer: $name" }
    if ($certificate) {
        & $signTool verify /pa $installer
        if ($LASTEXITCODE -ne 0) { throw 'Installer signature verification failed.' }
    }
    $zip = & (Join-Path $PSScriptRoot 'package-zip.ps1') -Installer $installer
    $null = New-Item -ItemType Directory -Force -Path $destination
    foreach ($file in @($installer, $zip)) {
        $target = Join-Path $destination ([IO.Path]::GetFileName($file))
        Copy-Item -LiteralPath $file -Destination $target -Force
        Write-Host "Built $target"
    }
}
finally {
    if ($encodedCertificate) { $env:WINDOWS_CERTIFICATE_BASE64 = $encodedCertificate }
    if ($password) { $env:WINDOWS_CERTIFICATE_PASSWORD = $password }
    try {
        if ($store) {
            $store.Dispose()
            $storePath = "Cert:\CurrentUser\$storeName"
            if (Test-Path -LiteralPath $storePath) { Remove-Item -LiteralPath $storePath -Recurse -Force }
        }
    }
    finally {
        if ($certificate) { $certificate.Dispose() }
        Remove-Item -LiteralPath $stage -Recurse -Force
    }
}
