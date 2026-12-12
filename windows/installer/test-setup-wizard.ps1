# The interactive runner has a clean desktop. Use the default Inno Setup choices,
# including "Launch PhD Project Manager" on the final page.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$desktop = [System.Windows.Automation.AutomationElement]::RootElement
$wizardClass = [System.Windows.Automation.PropertyCondition]::new(
    [System.Windows.Automation.AutomationElement]::ClassNameProperty, 'TWizardForm')
$buttonType = [System.Windows.Automation.PropertyCondition]::new(
    [System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::Button)
$deadline = [DateTime]::UtcNow.AddSeconds(90)
$lastPage = 'opening the wizard'
while ([DateTime]::UtcNow -lt $deadline) {
    Start-Sleep -Milliseconds 250
    $wizard = $desktop.FindFirst([System.Windows.Automation.TreeScope]::Children, $wizardClass)
    if (!$wizard -or $wizard.Current.Name -notlike '*PhD Project Manager*') { continue }
    $buttons = $wizard.FindAll([System.Windows.Automation.TreeScope]::Descendants, $buttonType)
    foreach ($button in $buttons) {
        if (!$button.Current.IsEnabled -or $button.Current.IsOffscreen) { continue }
        $name = ($button.Current.Name -replace '[&>]', '').Trim()
        if ($name -notin @('Next', 'Install', 'Finish')) { continue }
        Write-Host "Setup wizard: $name"
        $button.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
        if ($name -eq 'Finish') { return }
        $lastPage = $name
        break
    }
}
throw "Setup wizard timed out after $lastPage."
