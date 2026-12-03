# Runs a real Windows Update check on the runner through the background task (slow; dispatch it on purpose):
# gh workflow run screenshots.yml --ref <branch> -f steps=.claude/skills/run-deployment-toolkit/steps-background.ps1
Select-Tab 'Computer'
Invoke-Click $btnUpdate
$sw = [Diagnostics.Stopwatch]::StartNew()
$ticks = 0
while ($script:BackgroundTasks.Count -and $sw.Elapsed.TotalMinutes -lt 10) {
    Wait-UI 1000; $ticks++
    if ($ticks % 30 -eq 1) { Write-Host "windows update: $($updateInfo.Text)"; Save-Shot 'update-running' }
}
Write-Host "windows update done: $($updateInfo.Text) | $(@($updateList.Items) -join ' | ')"
Save-Shot 'update-done'
