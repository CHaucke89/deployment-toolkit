# Default steps: one screenshot per tab, then a response code typed into the Capture tab.
foreach ($page in @($tabs.TabPages)) {
    Select-Tab $page.Text
    Save-Shot ($page.Text -replace '\W', '-').ToLower()
}
Select-Tab 'Capture'
Set-Text $txtRequest '00000001'
Write-Host "response code: $($txtResponse.Text)"
if ($txtResponse.Text -ne '10000000') { throw "Expected response 10000000, got '$($txtResponse.Text)'" }
Save-Shot 'response-code'

# An invalid computer name shows a warning box (nothing is renamed); the driver captures and closes it.
Select-Tab 'Computer'
Set-Text $nameBox '-bad-'
Invoke-Click $btnName
if ($script:dialogs -ne 1) { throw "Expected 1 dialog, saw $script:dialogs" }

# Dark theme: one shot per tab, then back to light. The choice is saved to settings.json each time.
$chkDark.Checked = $true
Wait-UI 500
if ((Get-ThemeSetting) -ne 'Dark') { throw "Expected saved theme Dark, got '$(Get-ThemeSetting)'" }
foreach ($page in @($tabs.TabPages)) {
    Select-Tab $page.Text
    Save-Shot ((($page.Text -replace '\W', '-').ToLower()) + '-dark')
}
# What is really on screen (DrawToBitmap ignores the dark title bar and scroll bars); best effort on the runner.
Select-Tab 'Summary'
try {
    $script:shot++
    $bmp = New-Object System.Drawing.Bitmap($form.Width, $form.Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($form.Location, [System.Drawing.Point]::Empty, $form.Size)
    $g.Dispose(); $bmp.Save((Join-Path $OutDir ('{0:D2}-summary-dark-screen.png' -f $script:shot))); $bmp.Dispose()
} catch { Write-Host "screen capture failed: $($_.Exception.Message)" }
$chkDark.Checked = $false
Wait-UI 500
if ((Get-ThemeSetting) -ne 'Light') { throw "Expected saved theme Light, got '$(Get-ThemeSetting)'" }
Select-Tab 'Computer'
Save-Shot 'computer-light-again'

# -StartPage: the form's Load handler calls Select-StartPage; call it directly here.
Select-StartPage 'Users'
Wait-UI 300
if ($tabs.SelectedTab.Text -ne 'Users') { throw "Expected Users page, got '$($tabs.SelectedTab.Text)'" }
Save-Shot 'start-page-users'
Select-Tab 'Computer'

# Reopen task: registered with the right command, then removed when the toolkit loads (Reopen.ps1 runs it at load).
$scriptPath = Join-Path $root 'Install-Toolkit.ps1'   # the driver's boot copy has no ShowDialog
Register-ReopenTask $tabs.SelectedTab.Text
$t = Get-ScheduledTask -TaskName $script:ReopenTask -ErrorAction Stop
Write-Host ("reopen task: {0} {1} | trigger {2} user {3} | principal {4} {5} {6} | limit {7}" -f $t.Actions[0].Execute,
    $t.Actions[0].Arguments, $t.Triggers[0].CimClass.CimClassName, $t.Triggers[0].UserId, $t.Principal.UserId,
    $t.Principal.LogonType, $t.Principal.RunLevel, $t.Settings.ExecutionTimeLimit)
if ($t.Principal.RunLevel -ne 'Highest' -or $t.Actions[0].Arguments -notmatch '-StartPage "Computer"') { throw 'Reopen task has the wrong settings' }

# Run it now (stands in for the sign-in): the new instance should open on Computer and remove the task.
$logStart = (Get-Item -LiteralPath $script:LogFile).Length
Start-ScheduledTask -TaskName $script:ReopenTask
$opened = $false
for ($i = 0; $i -lt 60 -and -not $opened; $i++) {
    Wait-UI 500
    $fs = [IO.File]::Open($script:LogFile, 'Open', 'Read', 'ReadWrite'); $fs.Position = $logStart
    $new = (New-Object IO.StreamReader($fs)).ReadToEnd(); $fs.Dispose()
    $opened = $new -match 'Opened on the Computer page'
}
Write-Host "reopen task run: opened=$opened log:`n$new"
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match '-StartPage' } |
    ForEach-Object { Write-Host "stopping reopened toolkit $($_.ProcessId)"; Stop-Process -Id $_.ProcessId -Force }
$left = Get-ScheduledTask -TaskName $script:ReopenTask -ErrorAction SilentlyContinue
Write-Host "reopen task after run: $(if ($left) { "still there, last result $(($left | Get-ScheduledTaskInfo).LastTaskResult)" } else { 'removed' })"
if (-not $opened) { Write-Host 'reopen task run: the toolkit did not log opening on Computer (runner session may not allow it)' }

# Load-time removal, without running the task.
Register-ReopenTask 'Computer'
. (Join-Path $root 'src\lib\Reopen.ps1')
if (Get-ScheduledTask -TaskName $script:ReopenTask -ErrorAction SilentlyContinue) { throw 'Reopen task was not removed at load' }
Write-Host 'reopen task removed at load: ok'

# Release check (exe only, so stand in as an exe v3.0.0 with its header version label).
function Wait-ReleaseCheck { for ($i = 0; $i -lt 40 -and -not $script:releaseCheck.Done; $i++) { Wait-UI 500 } }
$toolkitVersion = '3.0.0.0'; $verText = 'v3.0.0'
$hdrVer = New-Label $header $verText 0 16 'Dim'
Set-Mono $hdrVer
$hdrVer.Left = $client.Width - $hdrVer.PreferredWidth - 16
Set-ControlTheme $hdrVer
# Reads the real version gist (text/plain JSON); any release after v3.0.0 shows the link.
$realApi = $script:ReleaseApi
$sw = [Diagnostics.Stopwatch]::StartNew(); Start-ReleaseWatch; $sw.Stop()
Write-Host "release check start took $($sw.ElapsedMilliseconds) ms"
Wait-ReleaseCheck
Write-Host "release check: tag $($script:releaseCheck.State.Tag) url $($script:releaseCheck.State.Url) error $($script:releaseCheck.Error)"
if (-not $script:hdrUpdate) { throw 'Expected an update link in the header' }
Write-Host "update link: '$($hdrUpdate.Text)' at $($hdrUpdate.Location) color $($hdrUpdate.LinkColor)"
Save-Shot 'update-link'
$chkDark.Checked = $true; Wait-UI 500
Save-Shot 'update-link-dark'
$chkDark.Checked = $false; Wait-UI 500

# Unreachable server: logged as an error, no second link.
$header.Controls.Remove($hdrUpdate); $script:hdrUpdate = $null
$script:ReleaseApi = 'https://nonexistent.invalid/releases/latest'
Start-ReleaseWatch
Wait-ReleaseCheck
Write-Host "release check offline: error $($script:releaseCheck.Error)"
if ($script:hdrUpdate) { throw 'No update link expected when the check fails' }

# Missing or private repo (404): unavailable, not an error, no link.
$script:ReleaseApi = 'https://api.github.com/repos/CHaucke89/no-such-repo-cdt/releases/latest'
Start-ReleaseWatch
Wait-ReleaseCheck
Write-Host "release check 404: unavailable $($script:releaseCheck.State.Unavailable) error $($script:releaseCheck.Error)"
if ($script:releaseCheck.Error -or $script:releaseCheck.State.Unavailable -ne 404 -or $script:hdrUpdate) { throw 'A 404 should mark the check unavailable with no error or link' }
$script:ReleaseApi = $realApi
Get-Content -LiteralPath $script:LogFile -Tail 40 | Select-String 'Update check' | ForEach-Object { Write-Host "log: $_" }

# Background tasks: output, a toolkit function passed in, a thrown error, and the close prompt while a named one runs.
$t1 = Start-BackgroundTask -Functions 'Test-ComputerName' -ArgumentList 'SITE-PC-01' -Work { param($State, $Name) $State.Valid = Test-ComputerName $Name; 'out' }
$t2 = Start-BackgroundTask -Work { param($State) throw 'boom' }
Wait-Tasks 30
Write-Host "task 1: valid=$($t1.State.Valid) result=$($t1.Result) error=$($t1.Error) | task 2: error=$($t2.Error)"
if (-not $t1.State.Valid -or "$($t1.Result)" -ne 'out' -or $t1.Error -or $t2.Error -ne 'boom') { throw 'Background task results are wrong' }
$before = $script:dialogs
[void](Start-BackgroundTask -Name 'Test task' -Work { param($State) Start-Sleep -Seconds 5 })
$form.Close()
Wait-UI 1000
Write-Host "close while busy: dialogs $before -> $script:dialogs, window visible $($form.Visible)"
if ($script:dialogs -ne $before + 1 -or -not $form.Visible) { throw 'Expected a close prompt answered No and the window to stay open' }
Wait-Tasks 30

# One installer at a time: a second install is refused (warning box) while an -Installer task runs.
$t3 = Start-BackgroundTask -Name 'Test install' -Installer -Functions 'Invoke-Program' -Work { param($State) $State.Code = Invoke-Program 'cmd.exe' '/c ping -n 3 127.0.0.1 >nul & exit 3' }
$before = $script:dialogs
$free = Test-InstallerFree
Wait-Tasks 30
Write-Host "installer guard: free while busy $free, dialogs $before -> $script:dialogs, exit code $($t3.State.Code), error $($t3.Error)"
if ($free -or $script:dialogs -ne $before + 1 -or $t3.State.Code -ne 3) { throw 'Installer guard or Invoke-Program is wrong' }
if (-not (Test-InstallerFree)) { throw 'Expected no installer running' }
