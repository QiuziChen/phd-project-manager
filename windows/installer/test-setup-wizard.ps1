# Test the normal Inno Setup wizard on a disposable Windows runner.
param ([Parameter(Mandatory)] [int] $SetupProcessId)
$ErrorActionPreference = 'Stop'
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted') { throw 'Requires a GitHub-hosted runner.' }

# Inno Setup runs its native Delphi buttons in a separate .tmp process.
# Look only in that process. UI Automation does not always expose TNewButton.
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class SetupWizard {
    private delegate bool Visitor(IntPtr hwnd, IntPtr param);
    [DllImport("user32.dll")] static extern bool EnumWindows(Visitor visit, IntPtr param);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr parent, Visitor visit, IntPtr param);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] static extern bool IsWindowEnabled(IntPtr hwnd);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr hwnd, StringBuilder name, int size);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern IntPtr SendMessageTimeout(
        IntPtr hwnd, uint msg, IntPtr size, StringBuilder text, uint flags, uint timeout, out IntPtr result);
    [DllImport("user32.dll")] static extern bool PostMessage(IntPtr hwnd, uint msg, IntPtr wParam, IntPtr lParam);

    public static string Advance(uint process) {
        string clicked = null;
        EnumWindows((window, unused) => {
            uint owner;
            GetWindowThreadProcessId(window, out owner);
            if (owner != process || !IsWindowVisible(window) || !IsWindowEnabled(window)) return true;
            EnumChildWindows(window, (button, ignored) => {
                if (!IsWindowVisible(button) || !IsWindowEnabled(button)) return true;
                var text = new StringBuilder(128);
                GetClassName(button, text, text.Capacity);
                if (!text.ToString().EndsWith("Button")) return true;
                IntPtr length;
                const uint WM_GETTEXT = 0x000D, BM_CLICK = 0x00F5;
                text.Clear();
                SendMessageTimeout(button, WM_GETTEXT, (IntPtr)text.Capacity, text, 2, 1000, out length);
                var label = text.ToString().Replace("&", "").Trim(' ', '>');
                if (label != "Next" && label != "Install" && label != "Finish") return true;
                if (PostMessage(button, BM_CLICK, IntPtr.Zero, IntPtr.Zero)) clicked = label;
                return clicked == null;
            }, IntPtr.Zero);
            return clicked == null;
        }, IntPtr.Zero);
        return clicked;
    }
}
'@

$deadline = [DateTime]::UtcNow.AddSeconds(90)
$lastPage = 'opening the wizard'
$wizard = $null
while ([DateTime]::UtcNow -lt $deadline) {
    Start-Sleep -Milliseconds 350
    if (!$wizard) {
        $wizard = Get-CimInstance Win32_Process -Filter "ParentProcessId=$SetupProcessId" |
            Where-Object Name -like '*.tmp' | Select-Object -First 1
        if (!$wizard) { continue }
        Write-Host "Found the Inno Setup wizard process: $($wizard.Name)"
    }
    $name = [SetupWizard]::Advance($wizard.ProcessId)
    if (!$name) { continue }
    Write-Host "Setup wizard: $name"
    if ($name -eq 'Finish') { return }
    $lastPage = $name
}
throw "Setup wizard timed out after $lastPage."
