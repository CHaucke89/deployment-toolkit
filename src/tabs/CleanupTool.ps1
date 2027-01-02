$tabClean = New-Page 'Cleanup Tool' 0xE74D

$grpDirty = New-Section $tabClean 'Needs cleanup' 14 330 20 300
$dirtyList = New-ListBox $grpDirty 0 26 300 304
$dirtyList.SelectionMode = 'MultiExtended'
$dirtyList.DisplayMember = 'Display'

$grpClean = New-Section $tabClean 'Already clean' 14 330 338 300
$cleanList = New-ListBox $grpClean 0 26 300 304
$cleanList.DisplayMember = 'Display'
$cleanList.SelectionMode = 'None'

[void](New-Label $tabClean ("Clean Selected deletes the selected versions' site data (registered users are kept) and opens Capture " +
    'to set the Site ID. Set Site IDs opens every installed version so you can set its Site ID.') 20 356 'Dim' $script:PageWidth 36)

$btnRefresh = New-Button $tabClean 'Refresh' 20 482 110
$btnSiteIds = New-Button $tabClean 'Set Site IDs' 138 482 120
$btnClean   = New-Button $tabClean 'Clean Selected' 506 482 -Primary
$btnClean.Enabled = $false

function Update-CleanupLists {
    $dirtyList.Items.Clear()
    $cleanList.Items.Clear()
    foreach ($v in (Get-CaptureVersions)) {
        if ($v.Dirty) { [void]$dirtyList.Items.Add($v) } else { [void]$cleanList.Items.Add($v) }
    }
    $any = $dirtyList.Items.Count + $cleanList.Items.Count
    Set-EmptyNote $dirtyList $(if ($dirtyList.Items.Count) { '' } elseif ($any) { 'No versions need cleanup.' } else { 'No Capture data on this computer.' })
    Set-EmptyNote $cleanList $(if ($cleanList.Items.Count -or -not $any) { '' } else { 'No clean versions.' })
    for ($i = 0; $i -lt $dirtyList.Items.Count; $i++) { $dirtyList.SetSelected($i, $true) }
    $btnClean.Enabled = ($dirtyList.SelectedItems.Count -gt 0)
}

$btnRefresh.Add_Click({ Update-CleanupLists })
$dirtyList.Add_SelectedIndexChanged({ $btnClean.Enabled = ($dirtyList.SelectedItems.Count -gt 0) })
$tabs.Add_SelectedIndexChanged({
    if ($tabs.SelectedTab -eq $tabClean) { Update-CleanupLists }
})

# Opens a Capture version with the trainer login filled in and waits until it is closed again.
function Wait-CaptureClosed([string]$Display, [string]$Exe) {
    $text = "Waiting for $Display to close..."
    Enter-Busy $text
    try {
        Start-CaptureSignIn -Install ([pscustomobject]@{ Display = $Display; Exe = $Exe }) -Quiet
        $task = $script:signInTask
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        while ((Test-TaskRunning $task) -or (Get-CaptureProcess $Exe)) {
            $line = if ($task.Done -and $task.State.Outcome -ne 'Filled') { "Paste the login with Ctrl+V. $text" } else { $text }
            Set-Status ("{0}`nElapsed: {1:mm\:ss}" -f $line, $sw.Elapsed)
            Start-Sleep -Milliseconds 250
        }
        # The sign-in could not open it: open it without the login, which throws if Capture itself won't start.
        if ($task.State.Outcome -eq 'NotOpened') {
            [void](Invoke-WithProgress $Exe $null (Split-Path -Parent $Exe) 'Normal' $text)
        }
    } finally { Exit-Busy }
}

$btnClean.Add_Click({
    $selected = @($dirtyList.SelectedItems)
    if ($selected.Count -eq 0) { return }
    if (-not (Test-CaptureInstallIdle)) { return }

    $names = ($selected | ForEach-Object { $_.Display }) -join "`n"
    if (-not (Confirm-Message "Clean the database for:`n$names`n`nThis deletes site data and cannot be undone." 'Warning' -DefaultNo)) { return }

    try {
        foreach ($v in $selected) {
            Write-Log "Cleaning database for $($v.Name)"
            Enter-Busy "Cleaning $($v.Display)..."
            Clear-CaptureDatabase $v.Name
            Rename-CaptureLogFiles $v.Name
            Exit-Busy
            Write-Log "Cleaned database for $($v.Name)"

            $exe = Join-Path $script:CaptureProgramRoot "$($v.Name)\Capture.exe"
            if (-not (Test-Path -LiteralPath $exe)) {
                Show-Message "Cleaned $($v.Display), but Capture was not found at:`n$exe`nSet the Site ID manually." 'Warning'
                continue
            }
            Show-Message "Site ID MUST be set. Click OK to open $($v.Display) with the trainer login filled in." 'Warning'
            Wait-CaptureClosed $v.Display $exe
        }

        try {
            Set-SsctPasswordExpired
            Show-Message 'Cleanup complete.' 'Information'
        } catch {
            Show-Message "Databases cleaned, but SSCT passwords were NOT expired:`n$($_.Exception.Message)" 'Warning'
        }
    } catch {
        Exit-Busy
        Show-Message "Cleanup failed:`n$($_.Exception.Message)" 'Error'
    }
    Update-CleanupLists
})

# Opens every installed version so the Site ID can be set. First copies Registered_Users.sdf to versions
# that have none (never overwriting one), so all versions know the site's users.
$btnSiteIds.Add_Click({
    if (-not (Test-CaptureInstallIdle)) { return }
    $installs = @(Get-CaptureInstalls)
    if ($installs.Count -eq 0) {
        Show-Message "No Capture installation found under:`n$script:CaptureProgramRoot" 'Warning'
        return
    }
    $names = ($installs | ForEach-Object { $_.Display }) -join "`n"
    if (-not (Confirm-Message "Open each version in turn to set its Site ID?`n$names`n`nVersions without registered users get a copy from another version. Existing registered users are never replaced.")) { return }

    $copied = @()
    try {
        $copied = @(Copy-RegisteredUsers @($installs | ForEach-Object { $_.Name }))
        if ($copied.Count -gt 0) { Write-Log ('Copied Registered_Users.sdf to: ' + ($copied -join ', ')) }
    } catch {
        Show-Message "Could not copy registered users:`n$($_.Exception.Message)" 'Warning'
    }
    foreach ($v in $installs) {
        Show-Message "Set the Site ID in $($v.Display), then close it.`nClick OK to open it with the trainer login filled in." 'Information'
        try { Wait-CaptureClosed $v.Display $v.Exe }
        catch { Show-Message "Could not open $($v.Display):`n$($_.Exception.Message)" 'Error' }
    }
    Update-CleanupLists
    $done = 'Site IDs done.'
    if ($copied.Count -gt 0) {
        $done += "`nRegistered users were copied to: " + (($copied) -join ', ')
    }
    Show-Message $done 'Information'
})
