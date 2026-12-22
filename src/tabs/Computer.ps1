# Tab: Computer (computer name, Site Photographer password, date/time, Windows Update)

$tabComputer = New-Page 'Computer' 0xE977

# Restarts the computer; the toolkit opens again on the current page at the next sign-in (lib\Reopen.ps1).
# Returns $false when Windows refused to restart.
function Restart-AndReopen([string]$Page = $tabs.SelectedTab.Text) {
    try { Register-ReopenTask $Page }
    catch { Write-Log "Could not register the '$script:ReopenTask' task: $($_.Exception.Message)" 'WARN' }
    Write-Log 'Restarting the computer'
    try { Restart-Computer -Force -ErrorAction Stop }
    catch {
        Remove-ReopenTask
        Show-Message "Could not restart the computer:`n$($_.Exception.Message)" 'Error'
        return $false
    }
    return $true
}

$grpName = New-Section $tabComputer 'Computer name' 14 98

[void](New-Label $grpName 'Current' 0 27 'Dim')
$nameCurrent = New-Label $grpName $env:COMPUTERNAME 110 26
Set-Mono $nameCurrent
$nameRestart = New-Label $grpName 'RESTART PENDING' 0 28 'BadgeWarn'
$nameRestart.Visible = $false

$nameBox = New-TextBox $grpName 0 50 476 -Mono
$nameBox.MaxLength = 15

$btnName = New-Button $grpName 'Rename Computer' 486 48 -Primary
$btnName.Enabled = $false

[void](New-Label $grpName 'Max 15 letters, digits or hyphens.' 0 77 'Dim')

Set-EnterButton $nameBox $btnName
$nameBox.Add_TextChanged({
    $btnName.Enabled = ($nameBox.Text.Trim().Length -gt 0 -and $nameBox.Text.Trim() -ne $env:COMPUTERNAME)
})

# Shows a rename that is waiting for a restart, here and in the header.
function Show-PendingRename([string]$NewName) {
    $nameCurrent.Text = "$env:COMPUTERNAME -> $NewName"
    $nameRestart.Left = $nameCurrent.Left + $nameCurrent.PreferredWidth + (Get-Scaled 8)
    $nameRestart.Visible = $true
    $hdrComputer.Text = $nameCurrent.Text
}

$btnName.Add_Click({
    $newName = $nameBox.Text.Trim()
    if (-not (Test-ComputerName $newName)) {
        Show-Message "'$newName' is not a valid computer name.`nUse 1-15 letters, digits or hyphens; no leading/trailing hyphen, and not only digits." 'Warning'
        return
    }

    Write-Log "Renaming computer '$env:COMPUTERNAME' to '$newName'"
    try {
        Rename-Computer -NewName $newName -Force -ErrorAction Stop
    } catch {
        Show-Message "Could not rename the computer:`n$($_.Exception.Message)" 'Error'
        return
    }

    Show-PendingRename $newName
    $nameBox.Clear()
    if (Confirm-Message "Computer renamed to '$newName'.`nRestart now to finish?") { [void](Restart-AndReopen) }
})

$grpPhoto = New-Section $tabComputer 'Site Photographer password' 124 98

function Update-PhotoLabel {
    $current = Get-PhotographerPassword
    if (-not $current) { $current = '<not set>' }
    $photoLabel.Text = $current
}

[void](New-Label $grpPhoto 'Current password' 0 27 'Dim')
$photoLabel = New-Label $grpPhoto '' 110 26
Set-Mono $photoLabel
Update-PhotoLabel

$photoBox = New-TextBox $grpPhoto 0 50 476 -Mono

$btnPhoto = New-Button $grpPhoto 'Set Password' 486 48 -Primary
$btnPhoto.Enabled = $false

[void](New-Label $grpPhoto 'Symbols, spaces and numbers are removed and the password is converted to lower case.' 0 77 'Dim')

Set-EnterButton $photoBox $btnPhoto
$photoBox.Add_TextChanged({ $btnPhoto.Enabled = ($photoBox.Text.Trim().Length -gt 0) })

$btnPhoto.Add_Click({
    $pass = ConvertTo-PhotographerPassword $photoBox.Text
    $photoBox.Text = $pass
    if (-not $pass) {
        Show-Message 'The password must contain at least one letter.' 'Warning'
        return
    }
    try {
        $saveError = Set-PhotographerPassword $pass
        if ($saveError) { Write-Log "Could not save the Site Photographer password: $saveError" 'WARN' }
        Update-PhotoLabel
        Show-Message "Site Photographer password updated to '$pass'." 'Information' $pass
    } catch {
        Show-Message "Site Photographer password NOT updated:`n$($_.Exception.Message)" 'Error'
    }
})

$grpTime = New-Section $tabComputer 'Date, time and time zone' 234 78

[void](New-Label $grpTime 'Time zone' 0 29 'Dim')
$tzCombo = New-ComboBox $grpTime 110 26 366
$tzCombo.DisplayMember = 'DisplayName'
foreach ($tz in $script:TimeZones) { [void]$tzCombo.Items.Add($tz) }

$btnSyncTime = New-Button $grpTime 'Sync Time' 486 24

[void](New-Label $grpTime 'Date and time' 0 57 'Dim')
$timeInfo = New-Label $grpTime '' 110 56
Set-Mono $timeInfo

# Shows the current time zone in the dropdown without triggering a change.
$script:tzLoading = $false
function Update-TimeInfo {
    [System.TimeZoneInfo]::ClearCachedData()
    $current = (Get-TimeZone).Id
    $script:tzLoading = $true
    for ($i = 0; $i -lt $tzCombo.Items.Count; $i++) {
        if ($tzCombo.Items[$i].Id -eq $current) { $tzCombo.SelectedIndex = $i; break }
    }
    $script:tzLoading = $false
    $timeInfo.Text = Get-Date -Format 'dd MMM yyyy HH:mm'
}
Update-TimeInfo

$tzCombo.Add_SelectedIndexChanged({
    if ($script:tzLoading -or $null -eq $tzCombo.SelectedItem) { return }
    try {
        Set-TimeZone -Id $tzCombo.SelectedItem.Id -ErrorAction Stop
        Write-Log "Time zone set to $($tzCombo.SelectedItem.Id)"
    } catch {
        Show-Message "Time zone NOT changed:`n$($_.Exception.Message)" 'Error'
    }
    Update-TimeInfo
})

$btnSyncTime.Add_Click({
    $btnSyncTime.Enabled = $false
    Write-Log 'Synchronizing the clock'
    [void](Start-BackgroundTask -Functions 'Invoke-Program', 'Sync-WindowsTime' -Work {
        param($State)
        $State.Code = Sync-WindowsTime
    } -OnTick {
        param($Task)
        $timeInfo.Text = 'Synchronizing... {0:mm\:ss}' -f $Task.Watch.Elapsed
    } -OnDone {
        param($Task)
        $btnSyncTime.Enabled = $true
        Update-TimeInfo
        $code = $Task.State.Code
        if ($Task.Error)    { Show-Message "Clock NOT synchronized:`n$($Task.Error)" 'Error' }
        elseif ($code -eq 0) { Show-Message 'Clock synchronized with the time server.' 'Information' }
        else { Show-Message "Clock NOT synchronized (w32tm exit code $code). Check the network connection and try again." 'Error' }
    })
})

$grpUpdate = New-Section $tabComputer 'Windows Update' 324 172

$updateInfo = New-Label $grpUpdate 'Click Check for Updates to see if this computer needs updates.' 0 28 '' 476 -Ellipsis
$updateList = New-ListBox $grpUpdate 0 52 476 118
$updateList.HorizontalScrollbar = $true
$updateList.SelectionMode       = 'None'
Set-Mono $updateList

$btnUpdate = New-Button $grpUpdate 'Check for Updates' 486 50
$btnInstallUpdates = New-Button $grpUpdate 'Install' 486 86 -Primary
$btnInstallUpdates.Enabled = $false

# Runs as a background task (ui\Background.ps1); searching and installing can take a long time.
# Install searches again because the COM update objects can't be handed between runspaces.
$updateWorker = {
    param($shared)
    $session = New-Object -ComObject Microsoft.Update.Session
    $session.ClientApplicationID = 'Deployment Toolkit'
    $result = $session.CreateUpdateSearcher().Search('IsInstalled=0 and IsHidden=0')
    if ($result.ResultCode -ge 4) { throw "search failed (result code $($result.ResultCode))" }
    $shared.Titles = @(foreach ($u in $result.Updates) { $u.Title })
    if (-not $shared.Install) { return }

    # Updates that need someone to click through their own prompt can't be installed silently.
    $todo = New-Object -ComObject Microsoft.Update.UpdateColl
    foreach ($u in $result.Updates) {
        if ($u.InstallationBehavior.CanRequestUserInput) { $shared.Skipped += $u.Title; continue }
        if (-not $u.EulaAccepted) { $u.AcceptEula() }
        [void]$todo.Add($u)
    }
    if ($todo.Count -eq 0) { throw 'none of the updates can be installed without user input' }

    $shared.Step = 'Downloading'
    $downloader = $session.CreateUpdateDownloader()
    $downloader.Updates = $todo
    [void]$downloader.Download()

    $shared.Step = 'Installing'
    $installer = $session.CreateUpdateInstaller()
    $installer.Updates = $todo
    $res = $installer.Install()
    $shared.Results = @(for ($i = 0; $i -lt $todo.Count; $i++) {
        [pscustomobject]@{ Title = $todo.Item($i).Title; Ok = ($res.GetUpdateResult($i).ResultCode -eq 2) }
    })
    $shared.RebootRequired = $res.RebootRequired
}

function Set-UpdateInfo([string]$Text, [string]$State, [string[]]$Lines) {
    Set-StatusLabel $updateInfo $Text $State
    $updateList.Items.Clear()
    foreach ($l in $Lines) { if ($l) { [void]$updateList.Items.Add($l) } }
}

$updateTick = {
    param($Task)
    $shared = $Task.State
    $text = if ($shared.Install) { 'Installing updates...' } else { 'Checking for updates...' }
    $step = if ($shared.Install -and $shared.Step -ne 'Checking') { " ($($shared.Step.ToLower()))" } else { '' }
    $updateInfo.Text = '{0} {1:mm\:ss}{2}' -f $text, $Task.Watch.Elapsed, $step
}

$updateDone = {
    param($Task)
    $shared = $Task.State
    $btnUpdate.Enabled = $true

    if ($Task.Error) {
        $what = if ($shared.Install) { 'install' } else { 'check for' }
        Set-UpdateInfo "Could not $what updates." 'Bad' @("Error: $($Task.Error)")
        Write-Log "Windows Update ($($shared.Step.ToLower())) failed: $($Task.Error)" 'ERROR'
        $btnInstallUpdates.Enabled = ($shared.Titles.Count -gt 0)
        return
    }

    if ($shared.Install) {
        $failed = @($shared.Results | Where-Object { -not $_.Ok })
        foreach ($r in $shared.Results) { Write-Log ("  {0}: {1}" -f $(if ($r.Ok) { 'Installed' } else { 'FAILED' }), $r.Title) }
        foreach ($t in $shared.Skipped) { Write-Log "  Skipped (needs user input): $t" 'WARN' }
        $installed = $shared.Results.Count - $failed.Count
        $text = "$installed of $($shared.Results.Count) updates installed."
        if ($shared.RebootRequired) { $text += ' Restart required.' }
        $result = if ($failed.Count) { 'Bad' } elseif ($shared.RebootRequired) { 'Warn' } else { 'Good' }
        $lines = @($shared.Results | ForEach-Object { "$(if ($_.Ok) { 'Installed' } else { 'Failed' }): $($_.Title)" }) +
            @($shared.Skipped | ForEach-Object { "Skipped (needs user input): $_" })
        Set-UpdateInfo $text $result $lines
        Write-Log "Windows Update: $text"
        $btnInstallUpdates.Enabled = ($failed.Count -gt 0)
        if ($shared.RebootRequired) {
            if (Confirm-Message 'Updates installed. Restart now to finish?') { [void](Restart-AndReopen) }
        }
        return
    }

    $count = $shared.Titles.Count
    if ($count -eq 0) {
        Set-UpdateInfo "Up to date (checked $(Get-Date -Format 'HH:mm'))." 'Good' @()
        Write-Log 'Windows Update: up to date'
        return
    }
    $noun = if ($count -eq 1) { 'update' } else { 'updates' }
    Set-UpdateInfo "$count $noun available." 'Warn' $shared.Titles
    Write-Log "Windows Update: $count $noun available"
    foreach ($t in $shared.Titles) { Write-Log "  $t" }
    $btnInstallUpdates.Enabled = $true
}

function Start-UpdateWorker([bool]$Install) {
    $btnUpdate.Enabled = $false
    $btnInstallUpdates.Enabled = $false
    $name = if ($Install) { 'Windows Update install' } else { 'Windows Update check' }
    [void](Start-BackgroundTask -Name $name -Installer:$Install -Work $updateWorker -OnTick $updateTick -OnDone $updateDone `
        -State @{ Install = $Install; Step = 'Checking'; Titles = @(); Results = @(); Skipped = @(); RebootRequired = $false })
}

$btnUpdate.Add_Click({
    Set-UpdateInfo 'Checking for updates...' '' @()
    Write-Log 'Checking for Windows updates'
    Start-UpdateWorker $false
})

$btnInstallUpdates.Add_Click({
    if (-not (Test-InstallerFree)) { return }
    Set-UpdateInfo 'Installing updates...' '' @($updateList.Items)
    Write-Log 'Installing Windows updates'
    Start-UpdateWorker $true
})

$tabs.Add_SelectedIndexChanged({
    if ($tabs.SelectedTab -eq $tabComputer) { Update-TimeInfo }
})
