$tabSummary = New-Page 'Summary' 0xE9D9

$grpChecks = New-Section $tabSummary 'Checks' 14 290
$statusView = New-ListView $grpChecks 264 @(@('Check', 170), @('Result', 340), @('Status', 90))
Set-Role $statusView 'Status'
$checksHint = New-Label $grpChecks "Double-click or press Enter to open a row's page, if it has one" 0 0 'Dim'
# The page isn't on the form yet, so set the font it will inherit before measuring.
$checksHint.Font = $script:UiFont
$checksHint.Left = (Get-Scaled $script:PageWidth) - $checksHint.PreferredWidth
# The heading's rule stops short of the hint instead of running under it.
$checksRule = @($grpChecks.Controls | Where-Object { (Get-Role $_) -eq 'Line' })[0]
$checksRule.Width = $checksHint.Left - $checksRule.Left - (Get-Scaled 10)
$grpProtocols = New-Section $tabSummary 'Protocols' 312 90
$protocolView = New-ListView $grpProtocols 64 @(@('Protocol', 220), @('Version', 120), @('Site ID', 150), @('SSO', 75))

$grpReport = New-Section $tabSummary 'Report' 410 72
[void](New-Label $grpReport 'Technician initials' 0 29 'Dim')
$initialsBox = New-TextBox $grpReport 120 26 80 -Mono

[void](New-Label $grpReport 'Comments' 226 29 'Dim')
$commentsBox = New-Object System.Windows.Forms.TextBox
$commentsBox.Multiline  = $true
$commentsBox.ScrollBars = 'Vertical'
$commentsBox.Location   = New-Point 296 26
$commentsBox.Size       = New-Size 322 44
$grpReport.Controls.Add($commentsBox)

$btnSummaryRefresh = New-Button $tabSummary 'Refresh' 20 488 110
$btnLogFolder      = New-Button $tabSummary 'Open Log Folder' 138 488 130
$btnNoSheet        = New-Button $tabSummary 'No User Sheet' 378 488 120
$btnReport         = New-Button $tabSummary 'Save Report' 506 488 -Primary
Set-EnterButton $initialsBox $btnReport

$script:BadgeText = @{ Good = 'OK'; Warn = 'CHECK'; Bad = 'ACTION' }
$script:PageStates = @{}
$script:PageStateTips = @{ Good = 'Done'; Warn = 'Worth a look: see the Summary page'; Bad = 'Needs fixing: see the Summary page' }

# Colors the sidebar dots (Shell.ps1) from the latest check, with what the color means as a tooltip.
function Set-PageStates([hashtable]$States) {
    $script:PageStates = $States
    foreach ($b in $script:NavButtons) {
        $tip = [string]$script:PageStateTips[[string]$States[$b.Tag.Page.Text]]
        $script:LabelTip.SetToolTip($b, $tip)
        $b.AccessibleDescription = $tip
        $b.Invalidate()
    }
}

# Gathers everything on a background task; reading BitLocker, Wi-Fi and the users can take several seconds.
$summaryWork = {
    param($State)
    $info     = Get-MachineInfo
    $installs = @(Get-CaptureInstalls)
    $users    = @(try { Get-SiteUsers } catch { })
    $State.InstallCount = $installs.Count
    $State.UserCount    = $users.Count
    $State.Protocols    = @(Get-CaptureProtocols -WithSiteId)
    $State.DirtyCount   = @(Get-CaptureVersions | Where-Object { $_.Dirty }).Count
    $State.Rows = [ordered]@{
        'Computer name'    = $env:COMPUTERNAME
        'Service tag'      = $info.ServiceTag
        'Model'            = $info.Model
        'Date and time'    = Get-Date -Format 'dd MMM yyyy HH:mm'
        'Time zone'        = (Get-TimeZone).DisplayName
        'Wi-Fi'            = Get-WifiStatus
        'BitLocker'        = Get-BitLockerSummary
        'LogMeIn'          = if (Test-LogMeInInstalled) { 'Installed' } else { 'Not installed' }
        'Resolve MDM'      = if (Test-ResolveMdmEnrolled) { 'Enrolled' } else { 'Not enrolled' }
        'Capture' = if ($installs.Count) { ($installs | ForEach-Object { $_.Display }) -join ', ' } else { 'Not installed' }
        'Site users'       = if (-not $users.Count -and (Test-SsoOnly $State.Protocols)) { 'N/A - SSO only' } else { '{0} in the SSCT group' -f $users.Count }
    }
}

function Add-StatusRow([string]$Check, [string]$Result, [string]$State) {
    Add-ListRow $statusView @($Check, $Result, [string]$script:BadgeText[$State]) $State
}

function Update-Summary {
    if (Test-TaskRunning $script:summaryTask) { return }
    $btnSummaryRefresh.Enabled = $false
    $btnReport.Enabled = $false
    $statusView.Items.Clear()
    $protocolView.Items.Clear()
    Set-EmptyNote $protocolView ''
    Add-StatusRow 'Checking...' 'Checking this computer...' ''
    $script:summaryTask = Start-BackgroundTask -Work $summaryWork `
        -Functions 'Get-MachineInfo', 'Get-CaptureInstalls', 'Get-SiteUsers', 'Get-WifiStatus', 'Get-BitLockerSummary',
            'Test-LogMeInInstalled', 'Get-UninstallEntries', 'Test-ResolveMdmEnrolled', 'Get-CaptureProtocols', 'Get-CaptureVersions', 'Get-SiteIdFromLogs', 'Test-SsoOnly' `
        -Variables 'CaptureProgramRoot', 'CaptureDataRoot', 'SiteUserGroup' `
        -OnTick {
            param($Task)
            if ($statusView.Items.Count) { $statusView.Items[0].SubItems[1].Text = 'Checking this computer... {0:mm\:ss}' -f $Task.Watch.Elapsed }
        } -OnDone {
            param($Task)
            $btnSummaryRefresh.Enabled = $true
            $btnReport.Enabled = $true
            $script:summaryDoneAt = Get-Date
            $statusView.Items.Clear()
            if ($Task.Error) {
                Add-StatusRow 'Error' "Could not check this computer: $($Task.Error)" 'Bad'
                Write-Log "Summary check failed: $($Task.Error)" 'ERROR'
                Set-PageStates @{}
                return
            }
            $rows = $Task.State.Rows
            $states = @{
                'Wi-Fi'            = if ($rows['Wi-Fi'] -like 'Connected*') { 'Good' } else { 'Warn' }
                'BitLocker'        = Get-BitLockerState $rows['BitLocker']
                'LogMeIn'          = if ($rows['LogMeIn'] -eq 'Installed') { 'Good' } else { 'Bad' }
                'Resolve MDM'      = if ($rows['Resolve MDM'] -eq 'Enrolled') { 'Good' } else { 'Bad' }
                'Capture' = if ($Task.State.InstallCount) { 'Good' } else { 'Bad' }
                'Site users'       = Get-SiteUsersState $Task.State.UserCount $Task.State.Protocols
            }
            foreach ($k in $rows.Keys) { Add-StatusRow $k ([string]$rows[$k]) ([string]$states[$k]) }

            foreach ($p in $Task.State.Protocols) {
                Add-ListRow $protocolView @($p.Protocol, $p.Version, $(if ($p.SiteID) { $p.SiteID } else { 'Not set' }), $(if ($p.SSO) { 'Yes' } else { 'No' }))
            }
            if (-not $protocolView.Items.Count) { Set-EmptyNote $protocolView 'No protocols installed.' }
            Set-PageStates (Get-PageStates $states $Task.State.Protocols $Task.State.DirtyCount)
        }
}

# True when the technician's initials are filled in; otherwise asks for them.
function Test-Initials([string]$Action) {
    if ($initialsBox.Text.Trim()) { return $true }
    Show-Message "Enter your initials before $Action." 'Warning'
    [void]$initialsBox.Focus()
    return $false
}

function Get-SummaryText {
    $lines = @("QC report - $env:COMPUTERNAME", '')
    foreach ($item in $statusView.Items) { $lines += '{0}: {1}' -f $item.Text, $item.SubItems[1].Text }
    $lines += '', 'Protocols:'
    if ($protocolView.Items.Count -eq 0) { $lines += '  None installed' }
    foreach ($item in $protocolView.Items) {
        $lines += '  {0} ({1}) - Site ID: {2}, SSO: {3}' -f $item.Text, $item.SubItems[1].Text, $item.SubItems[2].Text, $item.SubItems[3].Text
    }
    $lines += '', "Technician: $($initialsBox.Text.Trim())", "Comments: $($commentsBox.Text.Trim())"
    return ($lines -join "`r`n")
}

$btnSummaryRefresh.Add_Click({ Update-Summary })
$btnNoSheet.Add_Click({
    if (-not (Test-Initials 'adding the note')) { return }
    $commentsBox.Text = Add-NoSheetNote $commentsBox.Text $initialsBox.Text (Get-Date)
    # Without a set cursor, tabbing into the box selects the whole text and the next key would replace it.
    $commentsBox.SelectionStart = $commentsBox.TextLength
})

# Opens the toolkit's log folder (DeployToolkit.log, plus DeployToolkit.1.log once the log has rolled over) in Explorer.
$btnLogFolder.Add_Click({
    try {
        if (-not (Test-Path -LiteralPath $script:LogDir)) { New-Item -ItemType Directory -Path $script:LogDir -Force | Out-Null }
        Start-Process -FilePath explorer.exe -ArgumentList ('"{0}"' -f $script:LogDir)
    } catch {
        Show-Message "Could not open the log folder:`n$script:LogDir`n$($_.Exception.Message)" 'Error'
    }
})

# Opens the page that fixes a check (Status.ps1's CheckPages); a protocol row opens the Cleanup Tool for its Site ID.
$statusView.Add_ItemActivate({
    $item = $statusView.SelectedItems | Select-Object -First 1
    if ($item -and $script:CheckPages[$item.Text]) { [void](Select-Page $script:CheckPages[$item.Text]) }
})
$protocolView.Add_ItemActivate({ [void](Select-Page $script:SiteIdPage) })

# The Summary checks again each time it opens. The sidebar dots come from the same check, so it also runs at
# launch and, at most every 10 seconds, when leaving another page, to catch what was just fixed there.
$script:summaryDoneAt = [datetime]::MinValue
$tabs.Add_SelectedIndexChanged({
    if ($tabs.SelectedTab -eq $tabSummary -or ((Get-Date) - $script:summaryDoneAt).TotalSeconds -ge 10) { Update-Summary }
})
$form.Add_Load({ Update-Summary })

# Saves a JPG picture of the window, plus a .txt and a copy of the toolkit log with the same name.
$btnReport.Add_Click({
    if (-not (Test-Initials 'saving the report')) { return }
    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Filter   = 'JPEG image (*.jpg)|*.jpg'
    $dlg.FileName = 'QC_{0}_{1}' -f $env:COMPUTERNAME, (Get-Date -Format 'ddMMMyyyyHHmmss')
    $dlg.InitialDirectory = [Environment]::GetFolderPath('Desktop')
    if ($dlg.ShowDialog($form) -ne [System.Windows.Forms.DialogResult]::OK) { return }

    try {
        $form.Refresh()
        $bmp = New-Object System.Drawing.Bitmap($form.Width, $form.Height)
        $form.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle(0, 0, $form.Width, $form.Height)))
        $bmp.Save($dlg.FileName, [System.Drawing.Imaging.ImageFormat]::Jpeg)
        $bmp.Dispose()
        $txt = [System.IO.Path]::ChangeExtension($dlg.FileName, '.txt')
        Set-Content -LiteralPath $txt -Value (Get-SummaryText) -Encoding UTF8
        $saved = "$($dlg.FileName)`n$txt"
        if (Test-Path -LiteralPath $script:LogFile) {
            $log = [System.IO.Path]::ChangeExtension($dlg.FileName, '.log')
            Copy-Item -LiteralPath $script:LogFile -Destination $log -Force
            $saved += "`n$log"
        }
        Show-Message "Report saved:`n$saved" 'Information'
    } catch {
        Show-Message "Report NOT saved:`n$($_.Exception.Message)" 'Error'
    }
})
