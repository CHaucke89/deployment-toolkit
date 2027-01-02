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
if ($script:dialogs -ne 1 -or $script:dialogText -notmatch 'not a valid computer name') { throw "Expected the invalid name warning, saw $script:dialogs dialog(s): $script:dialogText" }

# Summary: No User Sheet asks for initials first, then adds its note to the comments, once.
Select-Tab 'Summary'
$before = $script:dialogs
Invoke-Click $btnNoSheet
if ($script:dialogs -ne $before + 1 -or $commentsBox.Text) { throw 'No User Sheet should ask for initials and add nothing' }
Set-Text $initialsBox 'AB'
Set-Text $commentsBox 'Example comment'
Invoke-Click $btnNoSheet
Invoke-Click $btnNoSheet
Write-Host "no user sheet: '$($commentsBox.Text -replace "`r`n", ' | ')'"
if ($commentsBox.Text -cnotmatch '^No user sheet provided\. AB \d{2}[A-Z]{3}\d{4}\r\nExample comment$') { throw 'The no user sheet note is wrong' }
if (-not (Get-SummaryText).Contains("Comments: $($commentsBox.Text)")) { throw 'The note is missing from the report text' }
Save-Shot 'no-user-sheet'
Set-Text $initialsBox ''
Set-Text $commentsBox ''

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
if (-not $opened) { throw 'The reopened toolkit did not log opening on Computer' }
if ($left) { throw 'The reopened toolkit did not remove its task' }

# Load-time removal, without running the task.
Register-ReopenTask 'Computer'
. (Join-Path $root 'src\lib\Reopen.ps1')
if (Get-ScheduledTask -TaskName $script:ReopenTask -ErrorAction SilentlyContinue) { throw 'Reopen task was not removed at load' }
Write-Host 'reopen task removed at load: ok'

# Release check (exe only, so stand in as an exe v0.1.0 with its header version label).
function Wait-ReleaseCheck { for ($i = 0; $i -lt 40 -and -not $script:releaseCheck.Done; $i++) { Wait-UI 500 } }
$toolkitVersion = '0.1.0.0'; $verText = 'v0.1.0'
$hdrVer = New-Label $header $verText 0 16 'Dim'
Set-Mono $hdrVer
$hdrVer.Left = $client.Width - $hdrVer.PreferredWidth - 16
Set-ControlTheme $hdrVer
# Reads the real version gist (text/plain JSON); any release after v0.1.0 shows the link.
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
if (-not $script:releaseCheck.Error -or $script:hdrUpdate) { throw 'An unreachable server should be an error with no update link' }

# Missing gist (404): unavailable, not an error, no link. (api.github.com answers 403 when the runner's IP is rate limited.)
$script:ReleaseApi = 'https://gist.githubusercontent.com/CHaucke89/00000000000000000000000000000000/raw/cdt-version.json'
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

# Capture install in the background: a fake setup.exe sleeps 3 s and asks for a reboot (3010).
$fakeDir = Join-Path $env:TEMP 'cdt-fake-capture\v9.9.9-test'
New-Item -ItemType Directory -Path $fakeDir -Force | Out-Null
Add-Type -OutputType ConsoleApplication -OutputAssembly (Join-Path $fakeDir 'setup.exe') -TypeDefinition @'
public static class CdtFakeSetup { public static int Main(string[] a) { System.Threading.Thread.Sleep(3000); return 3010; } }
'@
Select-Tab 'Capture'
$list.SelectedItem = Add-InstallerItem $fakeDir
Wait-UI
$before = $script:dialogs
Invoke-Click $btnUsb
Wait-UI 1000
Write-Host "capture install running: scan $($btnScan.Enabled), browse $($btnBrowse.Enabled), install $($btnUsb.Enabled), form $($form.Enabled), text '$($usbInfo.Text)'"
if ($btnScan.Enabled -or $btnBrowse.Enabled -or $btnUsb.Enabled -or -not $form.Enabled -or $usbInfo.Text -notmatch 'Installing') { throw 'Expected the install to run in the background with its buttons disabled' }
Save-Shot 'capture-installing'
$idle = Test-CaptureInstallIdle
Wait-Tasks 30
Write-Host "capture install done: idle while busy $idle, dialogs $before -> $script:dialogs, text '$($usbInfo.Text)'"
if ($idle -or $script:dialogs -ne $before + 2 -or -not $btnScan.Enabled -or -not $btnUsb.Enabled -or $usbInfo.Text -notmatch 'Restart to finish') { throw 'Capture install guard or result is wrong' }
Save-Shot 'capture-installed'
# A wrapped status line keeps its dot in its own column.
Set-StatusLabel $lblTrainer 'Trainer login filled in. Type the password in Capture.' 'Good'
$trainerDot = $script:StatusDots[$lblTrainer]
Wait-UI
Write-Host "trainer status: dot visible $($trainerDot.Visible) at $($trainerDot.Left), text at $($lblTrainer.Left)"
if (-not $trainerDot.Visible -or $lblTrainer.Left -lt $trainerDot.Right -or $lblTrainer.Text -match $script:Dot) { throw 'Expected the dot in its own column' }
Save-Shot 'trainer-status-wrapped'
Invoke-UsbScan
Write-Host "after rescan: text '$($usbInfo.Text)', color $($usbInfo.ForeColor.Name), role '$(Get-Role $usbInfo)'"
if ($usbInfo.ForeColor -ne $script:Theme.Text -or (Get-Role $usbInfo)) { throw 'A new scan should reset the install result color' }

# Installers are listed by sponsor, billing code and version, with the folder name dimmed beside them.
$names = 'Acme AX-101 (-1234) (2026-08-13) (v6.1.0) Part 1', 'Acme AX-101 (-1234) (2026-08-13) (v6.1.0) Part 2', 'Big Pharma AB12-345 (-5678) (v6.0.2)'
foreach ($f in $names) { [void](Add-InstallerItem "C:\$f") }
Update-InstalledMarks
$list.SelectedIndex = 1
$shown = @($list.Items | ForEach-Object { "$($_.Display) | $($_.Detail)" })
Write-Host "installer labels: $($shown -join '; ')"
if ($shown[0] -ne "Acme-1234 (v6.1.0) | $($names[0])" -or $shown[1] -ne "Acme-1234 (v6.1.0) | $($names[1])" -or $shown[2] -ne "Big Pharma-5678 (v6.0.2) | $($names[2])") { throw 'Installer labels are wrong' }
Save-Shot 'installer-labels'
$list.Items.Clear()

# Setup page: a profile picked with Load Profile... lists its steps; a bad time zone is reported, the rest still used.
$profilePath = Join-Path $env:TEMP 'site-profile.json'
Set-Content -LiteralPath $profilePath -Encoding UTF8 -Value (@{
    Site = '045'; ComputerName = 'EXC-{Serial}'; TimeZone = (Get-TimeZone).Id; Sponsor = 'Not A Sponsor'
    Installers = @('Example Study (v6.1.0)'); Users = @(@{ First = 'Jane'; Last = 'Doe' })
    Scripts = @{ 'BGInfo' = $false }; ResolveMdm = $true
} | ConvertTo-Json -Depth 4)
$script:SetupProfilePath = $profilePath
Select-Tab 'Setup'
Wait-Tasks 60
$rows = @($stepView.Items | ForEach-Object { '{0}={1}' -f $_.Text, $_.SubItems[2].Text })
Write-Host "setup: '$($profileInfo.Text)' | '$($profileProblems.Text)' | $($rows -join ', ')"
$order = @($script:SetupSteps | ForEach-Object { $_.Kind }) -join ','
if ($order -ne 'ComputerName,TimeZone,SyncTime,Restart,Capture,User,Script,ResolveMdm' -or $rows[1] -ne 'Time zone=DONE' -or
    $rows[3] -ne 'Restart=TO DO' -or $profileProblems.Text -notmatch 'Not A Sponsor') { throw "Setup page did not list the profile as expected: $order" }
Save-Shot 'setup-profile'

# Run Step creates the profile's site user (this runner is throwaway); the list then shows it as done.
$kinds = @($script:SetupSteps | ForEach-Object { $_.Kind })
$stepView.Items[[array]::IndexOf($kinds, 'User')].Selected = $true
Wait-UI
Invoke-Click $btnRunStep
Wait-Tasks 60
$userRow = $stepView.Items[[array]::IndexOf($kinds, 'User')]
Write-Host "setup run step: user row '$($userRow.SubItems[1].Text)' $($userRow.SubItems[2].Text), jdoe exists $([bool](Get-LocalUser jdoe -ErrorAction SilentlyContinue))"
if ($userRow.SubItems[2].Text -ne 'DONE') { throw 'Run Step did not create the site user' }

# A failing step stops the run: Resolve MDM has no package on the runner, so the script step after it never runs.
Start-SetupRun @([array]::IndexOf($kinds, 'ResolveMdm'), [array]::IndexOf($kinds, 'Script'))
Wait-UI 1500
Save-Shot 'setup-run-stopped'
Wait-Tasks 60
$results = $script:setupRun.State.Results
Write-Host "setup run stopped: $($results.Count) result(s), first '$($results[0].Text)'"
if ($results.Count -ne 1 -or $results[0].Ok) { throw 'Expected the run to stop at Resolve MDM' }

# Capture is offered as soon as it is installed, while the next step still runs. Stand-in steps: Capture ends at once, the rest take 4 s.
function Invoke-SetupStep($Step, $Context) {
    if ($Step.Kind -ne 'Capture') { Start-Sleep -Seconds 4 }
    return New-StepResult $true 'Done'
}
$offerRun = @([array]::IndexOf($kinds, 'Capture'), [array]::IndexOf($kinds, 'ResolveMdm'))
$before = $script:dialogs
Start-SetupRun $offerRun
while ($script:dialogs -eq $before -and (Test-TaskRunning $script:setupRun)) { Wait-UI 50 }
$midRun = Test-TaskRunning $script:setupRun
Save-Shot 'setup-capture-offered'
Wait-Tasks 60
Write-Host "capture offer: while running $midRun, dialogs $before -> $script:dialogs"
if (-not $midRun -or $script:dialogs -ne $before + 2) { throw 'Expected the Capture offer mid-run, then the finish message' }

# The run ends while the offer is still open: the finish message waits for the answer.
Update-Setup
Wait-Tasks 60
$before = $script:dialogs
$script:lateBoxes = 0
$lateWatch = New-Object System.Windows.Forms.Timer
$lateWatch.Interval = 200
$lateWatch.Add_Tick({
    if (-not $script:setupRun.Done -or -not $script:setupRun.State.Offering) { return }
    $script:openBoxes = 0
    $count = { param($h, $l) if ([DrvWin]::IsWindowVisible($h) -and [DrvWin]::Cls($h) -eq '#32770') { $script:openBoxes++ }; return $true }
    [void][DrvWin]::EnumThreadWindows([DrvWin]::GetCurrentThreadId(), $count, [IntPtr]::Zero)
    $script:lateBoxes = [math]::Max($script:lateBoxes, $script:openBoxes)
})
$dlgTimer.Interval = 8000
$lateWatch.Start()
Start-SetupRun $offerRun
while ($script:dialogs -eq $before) { Wait-UI 50 }
$lateWatch.Stop()
$dlgTimer.Interval = 300
Wait-Tasks 60
Write-Host "late capture answer: boxes open after the run ended $script:lateBoxes, dialogs $before -> $script:dialogs, refresh $($btnSetupRefresh.Enabled)"
if ($script:lateBoxes -ne 1 -or $script:dialogs -ne $before + 2 -or -not $btnSetupRefresh.Enabled) { throw 'Expected the finish message to wait for the Capture offer' }
. (Join-Path $root 'src\lib\SetupRun.ps1')
Remove-Item -LiteralPath $profilePath

# A .NET error box (not a #32770 dialog) would hang the run, so this logs and closes any such window.
$watch = New-Object System.Windows.Forms.Timer
$watch.Interval = 1000
$watch.Add_Tick({
    foreach ($f in @([System.Windows.Forms.Application]::OpenForms)) {
        if ($f -is [System.Windows.Forms.ThreadExceptionDialog]) {
            $text = @($f.Controls | ForEach-Object { $_.Text } | Where-Object { $_ }) -join ' | '
            Write-Host "ERROR BOX: $text"
            $f.Close()
            $script:errorBoxes++
        }
    }
})
$script:errorBoxes = 0
$watch.Start()

# Profile editor: filled in like a person would, shown without blocking (ShowDialog would wait), saved and read back.
function Save-DialogShot($Dialog, [string]$Name) {
    Write-Host "dialog shot $Name"
    Wait-UI 300
    $script:shot++
    $bmp = New-Object System.Drawing.Bitmap($Dialog.Width, $Dialog.Height)
    $Dialog.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle(0, 0, $Dialog.Width, $Dialog.Height)))
    $path = Join-Path $OutDir ('{0:D2}-{1}.png' -f $script:shot, $Name)
    $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
    Write-Host "shot $path"
}
function Show-FilledEditor {
    $dlg = New-ProfileEditor $null
    $pe = $script:pe
    $pe.Code.Text = 'abc123'
    $pe.Site.Text = '045'
    $pe.Photo.Text = 'Sun Flower'
    for ($i = 0; $i -lt $pe.TimeZone.Items.Count; $i++) { if ($pe.TimeZone.Items[$i].Id -eq 'Eastern Standard Time') { $pe.TimeZone.SelectedIndex = $i } }
    Add-ProfileInstallers @('Example Study (v6.1.0) Part 1', 'Example Study (v6.1.0) Part 2') $false ''
    $pe.Installers.Controls[0].Checked = $true
    foreach ($u in @(@('Dr.', 'Jane', 'Doe'), @('', 'Sam', 'Lee'))) {
        $pe.Prefix.Text = $u[0]; $pe.First.Text = $u[1]; $pe.Last.Text = $u[2]
        Add-ProfileUserFromBoxes
    }
    $pe.Scripts['Reboot script'].SelectedItem = 'On'
    $pe.Scripts['BGInfo'].SelectedItem = 'On'
    $pe.Scripts['Windows Update script'].SelectedItem = 'Off'
    $pe.Mdm.Checked = $true
    $dlg.Show($form)
    return $dlg
}
$dlg = Show-FilledEditor
Write-Host "editor: $($dlg.GetType().Name), name preview '$($script:pe.NamePreview.Text)'"
if ($script:pe.NamePreview.Text -notmatch 'ABC123X045-1') { throw 'Editor did not build the computer name' }
Save-DialogShot $dlg 'profile-editor'
$editorPath = Join-Path $env:TEMP 'site-profile.json'
Save-SiteProfile (Get-ProfileEditorFields) $editorPath
# Closing with unsaved changes asks first; the driver answers No, so the editor stays open.
$before = $script:dialogs
$dlg.Close()
Wait-UI 800
Write-Host "editor close with changes: dialogs $before -> $script:dialogs, still visible $($dlg.Visible)"
if ($script:dialogs -ne $before + 1 -or -not $dlg.Visible) { throw 'Closing the editor with unsaved changes should ask first' }
$dlg.Dispose()
Write-Host "editor saved:`n$(Get-Content -Raw -LiteralPath $editorPath)"
$script:SetupProfilePath = $editorPath
Update-Setup
Wait-Tasks 60
$order = @($script:SetupSteps | ForEach-Object { '{0}:{1}' -f $_.Kind, $_.Target }) -join ', '
Write-Host "setup from editor: $order | problems '$($profileProblems.Text)'"
if ($order -notmatch 'ComputerName:ABC123X045-1' -or $order -notmatch 'Photographer:sunflower' -or $order -notmatch 'User:sle' -or $profileProblems.Text) { throw 'Setup did not use the saved profile' }
Save-Shot 'setup-from-editor'

# Edit Profile reads the file back into the form.
$dlg = New-ProfileEditor (Get-SiteProfileFields ([IO.File]::ReadAllText($editorPath)))
$pe = $script:pe
$back = '{0}|{1}|{2}|{3}|{4}|{5}|{6}' -f $pe.Code.Text, $pe.Site.Text, $pe.Laptop.Text, $pe.Photo.Text, $pe.TimeZone.SelectedItem.Id, $pe.Users.Items.Count, $pe.Scripts['Windows Update script'].SelectedItem
Write-Host "editor reload: $back"
if ($back -ne 'ABC123|045|1|sunflower|Eastern Standard Time|2|Off') { throw "Edit Profile did not read the profile back: $back" }
$dlg.Dispose()

# Values the form can't show are kept: a {Serial} name, an unknown time zone and sponsor.
$dlg = New-ProfileEditor (Get-SiteProfileFields '{"ComputerName":"EXC-{Serial}","TimeZone":"Mars","Sponsor":"Nobody","Scripts":{"Old":true}}')
$kept = Get-ProfileEditorFields
$keptText = '{0}|{1}|{2}|{3}' -f $kept.ComputerName, $kept.TimeZone, $kept.Sponsor, $kept.Scripts['Old']
Write-Host "editor keeps: $keptText | preview '$($script:pe.NamePreview.Text)'"
if ($keptText -ne 'EXC-{Serial}|Mars|Nobody|True') { throw "Edit Profile dropped values it can't show: $keptText" }
$dlg.Dispose()

$chkDark.Checked = $true
Wait-UI 500
$dlg = Show-FilledEditor
Save-DialogShot $dlg 'profile-editor-dark'
$dlg.Dispose()
$chkDark.Checked = $false
Wait-UI 500
$watch.Stop()
if ($script:errorBoxes) { throw "$script:errorBoxes .NET error box(es) while the profile editor was open" }

# Standalone editor: its own process (Profile-Editor.ps1, no toolkit), opened on the saved profile.
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$editorScript = Join-Path $root 'Profile-Editor.ps1'
$proc = Start-Process -FilePath $ps -PassThru -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "{0}" -ProfilePath "{1}"' -f $editorScript, $editorPath)
$sw = [Diagnostics.Stopwatch]::StartNew()
while ($sw.Elapsed.TotalSeconds -lt 30 -and -not $proc.HasExited) {
    $proc.Refresh()
    if ($proc.MainWindowHandle -ne [IntPtr]::Zero -and [DrvWin]::Txt($proc.MainWindowHandle) -like '*site-profile.json') { break }
    Wait-UI 250
}
Wait-UI 1500
$proc.Refresh()
$title = if ($proc.HasExited) { "(exited $($proc.ExitCode))" } else { [DrvWin]::Txt($proc.MainWindowHandle) }
Write-Host "standalone editor: '$title'"
if ($title -ne 'Site Profile Editor - site-profile.json') { if (-not $proc.HasExited) { $proc.Kill() }; throw "Standalone editor did not open the profile: $title" }
function Save-WindowShot([IntPtr]$Handle, [string]$Name) {
    $r = New-Object DrvWin+RECT; [void][DrvWin]::GetWindowRect($Handle, [ref]$r)
    $bmp = New-Object System.Drawing.Bitmap(($r.R - $r.L), ($r.B - $r.T))
    $g = [System.Drawing.Graphics]::FromImage($bmp); $hdc = $g.GetHdc()
    [void][DrvWin]::PrintWindow($Handle, $hdc, 2); $g.ReleaseHdc($hdc); $g.Dispose()
    $script:shot++
    $bmp.Save((Join-Path $OutDir ('{0:D2}-{1}.png' -f $script:shot, $Name))); $bmp.Dispose()
}
$h = $proc.MainWindowHandle
Save-WindowShot $h 'standalone-editor'

# Its Dark theme box switches the window to dark and saves the choice (clicked across processes with BM_CLICK).
$script:darkBox = [IntPtr]::Zero
[void][DrvWin]::EnumChildWindows($h, { param($c, $l) if ([DrvWin]::Txt($c) -eq 'Dark theme') { $script:darkBox = $c; return $false }; return $true }, [IntPtr]::Zero)
if ($script:darkBox -eq [IntPtr]::Zero) { $proc.Kill(); throw 'Standalone editor has no Dark theme box' }
[void][DrvWin]::SendMessage($script:darkBox, 0x00F5, [IntPtr]::Zero, [IntPtr]::Zero)
Wait-UI 1500
Write-Host "standalone dark theme: saved '$(Get-ThemeSetting)', exited $($proc.HasExited)"
Save-WindowShot $h 'standalone-editor-dark'
$proc.Kill()
if ((Get-ThemeSetting) -ne 'Dark') { throw 'The standalone editor did not save the Dark theme' }
Save-ThemeSetting 'Light'
Remove-Item -LiteralPath $editorPath
