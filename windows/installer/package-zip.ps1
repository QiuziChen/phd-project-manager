#Requires -Version 5.1
[CmdletBinding()]
param (
    [Parameter(Mandatory)] [string] $Installer
)

$ErrorActionPreference = 'Stop'
$file = Get-Item -LiteralPath $Installer
if ($file.Name -cnotmatch '^PhDProjectManager-(\d+\.\d+\.\d+)-win-(x64|arm64)-Setup\.exe$') {
    throw "Unexpected Windows installer name: $($file.Name)"
}
$version = $Matches[1]
$processor = if ($Matches[2] -eq 'x64') { 'Intel / AMD x64' } else { 'ARM64' }
$warning = switch ((Get-AuthenticodeSignature -LiteralPath $file.FullName).Status) {
    'Valid' { '' }
    'NotSigned' { "此安装程序没有发布者签名。若 Windows 提示「未知发布者」，请先确认文件来源。`r`n`r`n" }
    default { throw "Could not verify the installer signature: $_" }
}

$readme = @"
PhD Project Manager $version
Windows 11 · $processor

安装
1. 请先将 ZIP 压缩包全部解压。
2. 双击 $($file.Name)，按照向导完成安装。
3. 从开始菜单打开 PhD Project Manager。安装包已包含所需的 .NET 运行时。

${warning}开始使用
· 如需切换语言，请在 Settings → Display language 中选择「简体中文」。
· 点击「新建项目」，添加里程碑和任务，再到「日历」中排期。

退出、更新与数据
· 关闭主窗口后，应用会留在系统托盘。请右键点击托盘图标，选择「退出」或 Quit 后再更新。
· 数据保存在本机的 %LOCALAPPDATA%\PhDProjectManager\data.db，不会自动同步。
· 在 Windows 设置的「已安装的应用」中卸载后，本地数据库会保留。
"@

# Archive only these two entries, even if the staging directory contains other files.
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$path = Join-Path $file.DirectoryName $file.Name.Replace('-Setup.exe', '.zip')
$zip = [IO.Compression.ZipFile]::Open($path, [IO.Compression.ZipArchiveMode]::Create)
try {
    $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
        $zip, $file.FullName, $file.Name, [IO.Compression.CompressionLevel]::NoCompression)
    $writer = [IO.StreamWriter]::new($zip.CreateEntry('README.txt').Open(), [Text.UTF8Encoding]::new($true))
    try { $writer.WriteLine(($readme -replace '\r?\n', "`r`n")) }
    finally { $writer.Dispose() }
}
finally { $zip.Dispose() }
$path
