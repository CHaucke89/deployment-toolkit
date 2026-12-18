# Tab: Summary (machine status, installed protocols, QC report)

$tabSummary = New-Page 'Summary' 0xE9D9

$grpChecks = New-Section $tabSummary 'Checks' 14 290
$statusView = New-ListView $grpChecks 264 @(@('Check', 170), @('Result', 340), @('Status', 90))
Set-Role $statusView 'Status'
$checksHint = New-Label $grpChecks 'Double-click a row to open its page' 0 0 'Dim'
# The page isn't on the form yet, so set the font it will inherit before measuring.
$checksHint.Font = $script:UiFont
$checksHint.Left = $script:PageWidth - $checksHint.PreferredWidth
$checksHint.BringToFront()
$grpProtocols = New-Section $tabSummary 'Protocols' 312 90
$protocolView = New-ListView $grpProtocols 64 @(@('Protocol', 220), @('Version', 120), @('Site ID', 150), @('SSO', 75))

$grpReport = New-Section $tabSummary 'Report' 410 72
[void](New-Label $grpReport 'Technician initials' 0 29 'Dim')
$initialsBox = New-TextBox $grpReport 120 26 80 -Mono

[void](New-Label $grpReport 'Comments' 226 29 'Dim')
$commentsBox = New-Object System.Windows.Forms.TextBox
$commentsBox.Multiline  = $true
$commentsBox.ScrollBars = 'Vertical'
$commentsBox.Location   = New-Object System.Drawing.Point(296, 26)
$commentsBox.Size       = New-Object System.Drawing.Size(322, 44)
$grpReport.Controls.Add($commentsBox)

$btnSummaryRefresh = New-Button $tabSummary 'Refresh' 20 488 110
$btnLogFolder      = New-Button $tabSummary 'Open Log Folder' 138 488 130
$btnReport         = New-Button $tabSummary 'Save Report' 506 488 -Primary
Set-EnterButton $initialsBox $btnReport

$script:BadgeText = @{ Good = 'OK'; Warn = 'CHECK'; Bad = 'ACTION' }
$script:PageStates = @{}

# Colors the sidebar dots (Shell.ps1) from the latest check.
function Set-PageStates([hashtable]$States) {
    $script:PageStates = $States
    foreach ($b in $script:NavButtons) { $b.Invalidate() }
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
    $item = New-Object System.Windows.Forms.ListViewItem($Check)
    [void]$item.SubItems.Add($Result)
    [void]$item.SubItems.Add([string]$script:BadgeText[$State])
    $item.Tag = $State
    [void]$statusView.Items.Add($item)
}

function Update-Summary {
    if ($script:summaryTask -and -not $script:summaryTask.Done) { return }
    $btnSummaryRefresh.Enabled = $false
    $btnReport.Enabled = $false
    $statusView.Items.Clear()
    $protocolView.Items.Clear()
    Add-StatusRow 'Checking...' 'Checking this computer...' ''
    $script:summaryTask = Start-BackgroundTask -Work $summaryWork `
        -Functions 'Get-MachineInfo', 'Get-CaptureInstalls', 'Get-SiteUsers', 'Get-WifiStatus', 'Get-BitLockerSummary',
            'Test-LogMeInInstalled', 'Test-ResolveMdmEnrolled', 'Get-CaptureProtocols', 'Get-CaptureVersions', 'Get-SiteIdFromLogs', 'Test-SsoOnly' `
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
                $item = New-Object System.Windows.Forms.ListViewItem($p.Protocol)
                [void]$item.SubItems.Add($p.Version)
                [void]$item.SubItems.Add($(if ($p.SiteID) { $p.SiteID } else { 'Not set' }))
                [void]$item.SubItems.Add($(if ($p.SSO) { 'Yes' } else { 'No' }))
                [void]$protocolView.Items.Add($item)
            }
            Set-PageStates (Get-PageStates $states $Task.State.Protocols)
        }
}

# Text version of everything on this tab.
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
function Open-CheckPage([string]$Name) {
    $page = $tabs.TabPages | Where-Object { $_.Text -eq $Name } | Select-Object -First 1
    if ($page) { $tabs.SelectedTab = $page }
}
$statusView.Add_DoubleClick({
    $item = $statusView.SelectedItems | Select-Object -First 1
    if ($item -and $script:CheckPages[$item.Text]) { Open-CheckPage $script:CheckPages[$item.Text] }
})
$protocolView.Add_DoubleClick({ Open-CheckPage $script:SiteIdPage })

# The Summary checks again each time it opens. The sidebar dots come from the same check, so it also runs at
# launch and, at most every 10 seconds, when leaving another page, to catch what was just fixed there.
$script:summaryDoneAt = [datetime]::MinValue
$tabs.Add_SelectedIndexChanged({
    if ($tabs.SelectedTab -eq $tabSummary -or ((Get-Date) - $script:summaryDoneAt).TotalSeconds -ge 10) { Update-Summary }
})
$form.Add_Load({ Update-Summary })

# Saves a JPG picture of the window, plus a .txt and a copy of the toolkit log with the same name.
$btnReport.Add_Click({
    if (-not $initialsBox.Text.Trim()) {
        Show-Message 'Enter your initials before saving the report.' 'Warning'
        [void]$initialsBox.Focus()
        return
    }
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
