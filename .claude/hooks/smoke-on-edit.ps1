# PostToolUse hook: after a .ps1 edit, runs smoke.ps1 and hands its FAIL lines back to Claude (exit 2).
$hook = [Console]::In.ReadToEnd() | ConvertFrom-Json
$path = $hook.tool_input.file_path
if ($path -notlike '*.ps1') { exit 0 }

# *>&1 folds Write-Host (the information stream) into the output so the FAIL lines can be filtered.
$smoke = Join-Path $PSScriptRoot '../skills/run-deployment-toolkit/smoke.ps1'
$fails = @(& $smoke -Quick *>&1 | ForEach-Object { "$_" } | Where-Object { $_ -like 'FAIL *' })
if ($fails.Count -eq 0) { exit 0 }

[Console]::Error.WriteLine("smoke.ps1 failed after editing ${path}:")
$fails | ForEach-Object { [Console]::Error.WriteLine($_) }
exit 2
