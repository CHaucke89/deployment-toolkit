# User-guide screenshots: every page in the dark theme, filled with placeholder data instead of runner details.
# Shots are real screen captures (DrawToBitmap misses the dark title bar), cropped to the visible window frame.

Add-Type -Namespace GuideShot -Name Dwm -MemberDefinition @'
[StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
[DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr hwnd, int attr, out RECT rect, int size);
'@

function Save-ScreenShot([string]$Name, $Window = $form) {
    $Window.TopMost = $true
    $Window.Activate()
    Wait-UI 600
    # DWMWA_EXTENDED_FRAME_BOUNDS: the window without its invisible resize border. The 1px edge is trimmed too,
    # since on the runner it holds the border on the left/top and desktop pixels on the right/bottom.
    $r = New-Object GuideShot.Dwm+RECT
    [void][GuideShot.Dwm]::DwmGetWindowAttribute($Window.Handle, 9, [ref]$r, 16)
    $r.Left++; $r.Top++; $r.Right--; $r.Bottom--
    $w = $r.Right - $r.Left; $h = $r.Bottom - $r.Top
    $script:shot++
    $path = Join-Path $OutDir ('{0:D2}-{1}.png' -f $script:shot, $Name)
    $bmp = New-Object System.Drawing.Bitmap($w, $h)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size($w, $h)))
    $g.Dispose(); $bmp.Save($path); $bmp.Dispose()
    Write-Host "shot $path"
}

$chkDark.Checked = $true
Wait-UI 500

# Header: placeholder computer name, and the version label a built exe shows.
$hdrComputer.Text = 'SITE-PC-01'
if (-not $hdrVer) {
    $hdrVer = New-Label $header 'v4.0.1' 0 16 'Dim'
    Set-Mono $hdrVer
    $hdrVer.Left = $form.ClientSize.Width - $hdrVer.PreferredWidth - 16
    Set-ControlTheme $hdrVer
}

# Pre-flight badge and sidebar dots as on a ready site PC. Page refreshes recolor the dots, so every page sets them again.
Wait-Tasks 60
Show-PreflightResult @()
function Select-GuidePage([string]$Name) {
    Select-Tab $Name
    Set-PageStates @{ 'Remote Access' = 'Warn'; 'Capture' = 'Good'; 'Users' = 'Good'; 'Cleanup Tool' = 'Good' }
}

# --- Setup: a Run All after the restart, installing Capture ---
Select-GuidePage 'Setup'
Set-StatusLabel $profileInfo 'Site 045    (E:\ABC123X045-1.json)' 'Good'
Set-StatusLabel $profileProblems '' ''
$btnEditProfile.Enabled = $true
$stepView.Items.Clear()
$rows = @(
    @('Computer name', 'ABC123X045-1', 'DONE', 'Good'), @('Photographer password', 'sunflower', 'DONE', 'Good'),
    @('Time zone', 'Eastern Standard Time', 'DONE', 'Good'),
    @('Sync time', 'Internet time server  -  Clock synced', 'DONE', 'Good'), @('Restart', 'Finish the rename', 'DONE', 'Good'),
    @('LogMeIn', 'Example Sponsor  -  Installed', 'DONE', 'Good'),
    @('Capture', 'Example Study (v6.1.0) Part 1  -  02:14', 'RUNNING', 'Warn'),
    @('Site user', 'jdoe (Dr. Jane Doe)', 'TO DO', 'Warn'), @('Reboot script', 'On', 'DONE', 'Good'),
    @('BGInfo', 'On', 'TO DO', 'Warn'), @('Resolve MDM', 'Enroll', 'TO DO', 'Warn'))
foreach ($r in $rows) { Add-StepRow $r[0] $r[1] $r[2] $r[3] }
$stepView.Items[6].Selected = $true
foreach ($b in $btnRunAll, $btnRunStep, $btnSetupRefresh, $btnLoadProfile, $btnNewProfile, $btnEditProfile) { $b.Enabled = $false }
$btnGoToStep.Enabled = $true
Save-ScreenShot 'setup'

# --- Computer ---
Select-GuidePage 'Computer'
$nameCurrent.Text = 'SITE-PC-01'
$photoLabel.Text = '<not set>'
$tzId = 'Eastern Standard Time'
for ($i = 0; $i -lt $tzCombo.Items.Count; $i++) {
    if ($tzCombo.Items[$i].Id -eq $tzId) { $script:tzLoading = $true; $tzCombo.SelectedIndex = $i; $script:tzLoading = $false }
}
$timeInfo.Text = '18 Dec 2026 09:30'
Set-UpdateInfo '2 updates available' 'Warn' @(
    'Cumulative Update for Windows (KB0000001)',
    'Update for Microsoft Defender Antivirus (KB0000002)')
$btnInstallUpdates.Enabled = $true
Save-ScreenShot 'computer'

# --- Remote Access ---
Select-GuidePage 'Remote Access'
if ($lmiNote) { $lmiNote.Visible = $false }
$combo.Enabled = $true
$combo.Items.Clear()
[void]$combo.Items.Add([pscustomobject]@{ Sponsor = 'Example Sponsor'; DeployID = '' })
$combo.SelectedIndex = 0
Set-StatusLabel $lmiStatus 'LogMeIn is not installed.' 'Bad'
Set-StatusLabel $mdmStatus 'Enrolled in Resolve MDM.' 'Good'
$btnMdm.Enabled = $false
$bitLockerTimer.Enabled = $false
Set-StatusLabel $bitLockerInfo 'Drive C: Encrypting (42%)' 'Warn'
Save-ScreenShot 'remote-access'

# --- Capture ---
Select-GuidePage 'Capture'
$list.Items.Clear()
foreach ($f in @('E:\Acme AX-101 (-1234) (2026-08-13) (v6.1.0)', 'E:\Acme AX-101 (-1234) (2026-03-02) (v6.0.2)', 'E:\Globex GX-204 (-5678) (2025-11-20) (v5.9.1)')) { [void](Add-InstallerItem $f) }
$list.Items[1].Installed = $true
$list.SelectedIndex = 0
$usbInfo.Text = 'Found installer(s) in 3 folder(s). Select one:'
Set-Text $txtRequest '2DB727C1'
Save-ScreenShot 'capture'

# --- Users ---
Select-GuidePage 'Users'
$userList.Items.Clear()
foreach ($u in @(@('adoe', 'Alex Doe'), @('jsmith', 'Dr. Jamie Smith'), @('tlee', 'Taylor Lee'))) {
    [void]$userList.Items.Add([pscustomobject]@{ Name = $u[0]; FullName = $u[1]; Display = ('{0}    ({1})' -f $u[0], $u[1]) })
}
$userList.SelectedIndex = 0
Set-Text $userFirst 'Sam'
Set-Text $userLast 'Rivera'
Save-ScreenShot 'users'

# --- Cleanup Tool ---
Select-GuidePage 'Cleanup Tool'
$dirtyList.Items.Clear(); $cleanList.Items.Clear()
[void]$dirtyList.Items.Add([pscustomobject]@{ Name = 'Capture v6.1.0'; Display = 'Capture v6.1.0' })
[void]$cleanList.Items.Add([pscustomobject]@{ Name = 'Capture v6.0.2'; Display = 'Capture v6.0.2' })
$dirtyList.SetSelected(0, $true)
$btnClean.Enabled = $true
Save-ScreenShot 'cleanup'

# --- Summary ---
Select-GuidePage 'Summary'
$rows = @(
    @('Computer name', 'SITE-PC-01', $null), @('Service tag', 'ABC1234', $null), @('Model', 'Example Laptop 14', $null),
    @('Date and time', '18 Dec 2026 09:30', $null), @('Time zone', '(UTC-05:00) Eastern Time (US & Canada)', $null),
    @('Wi-Fi', 'Connected (Example-WiFi)', 'Good'), @('BitLocker', 'Encrypting (42%)', 'Warn'),
    @('LogMeIn', 'Installed', 'Good'), @('Resolve MDM', 'Enrolled', 'Good'),
    @('Capture', 'Capture v6.0.2, Capture v6.1.0', 'Good'), @('Site users', '3 in the SSCT group', 'Good'))
$statusView.Items.Clear()
foreach ($r in $rows) {
    $item = New-Object System.Windows.Forms.ListViewItem($r[0])
    [void]$item.SubItems.Add($r[1])
    [void]$item.SubItems.Add([string]$script:BadgeText[[string]$r[2]])
    $item.Tag = $r[2]
    [void]$statusView.Items.Add($item)
}
$protocolView.Items.Clear()
foreach ($p in @(,@('Example Study', 'Capture v6.1.0', '101', 'Yes'))) {
    $item = New-Object System.Windows.Forms.ListViewItem($p[0])
    foreach ($s in $p[1..3]) { [void]$item.SubItems.Add($s) }
    [void]$protocolView.Items.Add($item)
}
Set-Text $initialsBox 'AB'
Save-ScreenShot 'summary'

# --- Scripts ---
Select-GuidePage 'Scripts'
$states = @('On', 'On', 'Off')
for ($i = 0; $i -lt $scriptRows.Count; $i++) {
    $row = $scriptRows[$i]; $state = $states[$i % 3]
    Set-StatusLabel $row.State $state $(if ($state -eq 'On') { 'Good' } else { 'Bad' })
    $row.Install.Enabled = $false
    $row.On.Enabled      = ($state -eq 'Off')
    $row.Off.Enabled     = ($state -eq 'On')
}
$scriptsNote.Visible = $false
Save-ScreenShot 'scripts'

# --- Standalone profile editor (DeployToolkit-ProfileEditor.exe uses this same form) ---
$dlg = New-ProfileEditor $null -Standalone
$pe = $script:pe
$dlg.Text = 'Site Profile Editor - ABC123X045-1.json'
$pe.Code.Text = 'ABC123'
$pe.Site.Text = '045'
$pe.Photo.Text = 'sunflower'
for ($i = 0; $i -lt $pe.TimeZone.Items.Count; $i++) { if ($pe.TimeZone.Items[$i].Id -eq 'Eastern Standard Time') { $pe.TimeZone.SelectedIndex = $i } }
$pe.Sponsor.Items.Add('Example Sponsor') | Out-Null
$pe.Sponsor.SelectedItem = 'Example Sponsor'
Add-ProfileInstallers @('Example Study (v6.1.0) Part 1', 'Example Study (v6.1.0) Part 2') $false ''
$pe.Installers.Controls[0].Checked = $true
$pe.Prefix.Text = 'Dr.'; $pe.First.Text = 'Jane'; $pe.Last.Text = 'Doe'
Add-ProfileUserFromBoxes
$pe.Scripts['Reboot script'].SelectedItem = 'On'
$pe.Scripts['BGInfo'].SelectedItem = 'On'
$pe.Scripts['Windows Update script'].SelectedItem = 'Off'
$pe.Mdm.Checked = $true
$pe.SavedJson = ConvertTo-SiteProfileJson (Get-ProfileEditorFields)
$dlg.Show()
$pe.Site.Select($pe.Site.Text.Length, 0)
Save-ScreenShot 'profile-editor' $dlg
$dlg.TopMost = $false
$dlg.Dispose()

$chkDark.Checked = $false
Wait-UI 300
