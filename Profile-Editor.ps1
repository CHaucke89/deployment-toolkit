<#
.SYNOPSIS
    Site Profile Editor: makes and changes site-profile.json files without the rest of the toolkit.
    Uses the same form as the toolkit's Setup page (src\ui\ProfileEditor.ps1). Needs no administrator rights.
    Build-Toolkit-Exe.ps1 inlines the files in src\ProfileEditorLoadOrder.ps1 to build DeployToolkit-ProfileEditor.exe.

.PARAMETER ProfilePath
    Profile to open. Without it the editor starts on a new profile.

.PARAMETER CsvPath
    Sponsor CSV (Sponsor,DeployID). Defaults to sponsors.csv next to the script/exe, else the embedded copy.
#>
[CmdletBinding()]
param(
    [string]$ProfilePath,
    [string]$CsvPath
)

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$appTitle = 'Site Profile Editor'

# PS2EXE leaves $PSScriptRoot/$PSCommandPath empty.
$procPath = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
$isExe    = (Split-Path -Leaf $procPath) -notmatch '^(powershell|powershell_ise|pwsh)\.exe$'
if ($isExe) {
    $scriptPath = $null
    $scriptDir  = Split-Path -Parent $procPath
} else {
    $scriptPath = if ($PSCommandPath) { $PSCommandPath } else { $MyInvocation.MyCommand.Path }
    $scriptDir  = if ($scriptPath) { Split-Path -Parent $scriptPath } else { (Get-Location).Path }
}
if (-not $CsvPath) { $CsvPath = Join-Path $scriptDir 'sponsors.csv' }

# Build-Toolkit-Exe.ps1 replaces the next line with a snapshot of the CSV (fallback copy).
$EmbeddedCsv = $null # __EMBEDDED_CSV__

# __SOURCES_BEGIN__
$srcDir = Join-Path $scriptDir 'src'
foreach ($rel in (& (Join-Path $srcDir 'ProfileEditorLoadOrder.ps1'))) { . (Join-Path $srcDir $rel) }
# __SOURCES_END__

$sponsors = @(Get-Sponsors $CsvPath $EmbeddedCsv)
Set-ControlTheme $status

# New and Open close the window with Retry; a fresh one opens on the chosen file. $form is the open editor, so
# message boxes and the progress window belong to it.
$path = $ProfilePath
while ($true) {
    $fields = $null
    if ($path) {
        try { $fields = Get-SiteProfileFields ([System.IO.File]::ReadAllText($path)) } catch { }
        if (-not $fields) {
            [void][System.Windows.Forms.MessageBox]::Show("$path is not a site profile the editor can read.", $appTitle, 'OK', 'Warning')
            $path = $null
        }
    }
    $form = New-ProfileEditor $fields -Standalone
    $script:pe.Path = $path
    if ($path) { $form.Text = '{0} - {1}' -f $appTitle, (Split-Path -Leaf $path) }
    $result = $form.ShowDialog()
    $path = $script:pe.OpenPath
    Remove-ProfileEditor $form
    if ($result -ne [System.Windows.Forms.DialogResult]::Retry) { break }
}
Write-Log '==== Profile editor closed'
