# Windows PowerShell provides the .NET Framework UI Automation client used by this check.
param (
    [Parameter(Mandatory)] [long] $WindowHandle,
    [Parameter(Mandatory)] [string] $LanguageName
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes

function Find-Control($parent, $property, $value, $controlType = $null) {
    $condition = [System.Windows.Automation.PropertyCondition]::new($property, $value)
    if ($null -ne $controlType) {
        $type = [System.Windows.Automation.PropertyCondition]::new(
            [System.Windows.Automation.AutomationElement]::ControlTypeProperty, $controlType)
        $condition = [System.Windows.Automation.AndCondition]::new($condition, $type)
    }
    $deadline = [DateTime]::UtcNow.AddSeconds(12)
    do {
        $item = $parent.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $condition)
        if ($null -ne $item) { return $item }
        Start-Sleep -Milliseconds 150
    } while ([DateTime]::UtcNow -lt $deadline)
    throw "Could not find the '$value' control."
}

$window = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]::new($WindowHandle))
$idProperty = [System.Windows.Automation.AutomationElement]::AutomationIdProperty
$settings = Find-Control $window $idProperty 'NavSettings'
$settings.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
$selector = Find-Control $window $idProperty 'DisplayLanguage'
$selector.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand()
$language = Find-Control $selector ([System.Windows.Automation.AutomationElement]::NameProperty) $LanguageName ([System.Windows.Automation.ControlType]::ListItem)
$language.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
