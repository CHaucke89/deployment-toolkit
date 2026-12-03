# Tab: Remote Access (LogMeIn, Resolve MDM, BitLocker)

$tabRemote = New-Page 'Remote Access' 0xE8AF

# --- LogMeIn ---
$grpLmi = New-Section $tabRemote 'LogMeIn' 14 124

$sponsors = @(Get-Sponsors $CsvPath $EmbeddedCsv)

$lmiStatus = New-Label $grpLmi '' 0 27

$lmiLabel = New-Label $grpLmi 'Select the sponsor to install LogMeIn for:' 0 51 'Dim'

$combo = New-Object System.Windows.Forms.ComboBox
$combo.DropDownStyle = 'DropDownList'
$combo.Location      = New-Object System.Drawing.Point(0, 73)
$combo.Size          = New-Object System.Drawing.Size(476, 24)
$combo.DisplayMember = 'Sponsor'
foreach ($s in $sponsors) { [void]$combo.Items.Add($s) }
$grpLmi.Controls.Add($combo)

$btnLmi = New-Button $grpLmi 'Install LogMeIn' 486 71 -Primary
$btnLmi.Enabled = $false

if ($sponsors.Count -eq 0) {
    $combo.Enabled = $false
    $lmiNote = New-Object System.Windows.Forms.Label
    Set-StatusLabel $lmiNote "No sponsors available. CSV not found or empty: $CsvPath" 'Bad'
    $lmiNote.Location  = New-Object System.Drawing.Point(0, 102)
    $lmiNote.Size      = New-Object System.Drawing.Size($script:PageWidth, 18)
    $lmiNote.AutoEllipsis = $true
    $grpLmi.Controls.Add($lmiNote)
}

$combo.Add_SelectedIndexChanged({ $btnLmi.Enabled = ($null -ne $combo.SelectedItem) })

$script:lmiBusy = $false
$btnLmi.Add_Click({
    $choice = $combo.SelectedItem
    if ($null -eq $choice) { return }
    if (-not (Test-InstallerFree)) { return }
    if (Test-LogMeInInstalled) {
        $again = [System.Windows.Forms.MessageBox]::Show($form,
            "LogMeIn is already installed. Install it again for $($choice.Sponsor)?",
            $appTitle, 'YesNo', 'Question')
        if ($again -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    }

    $script:lmiBusy = $true
    $btnLmi.Enabled = $false
    $combo.Enabled = $false
    Write-Log "Installing LogMeIn for $($choice.Sponsor)"
    $msi = Join-Path $env:TEMP 'LogMeIn.msi'
    [void](Start-BackgroundTask -Name 'LogMeIn install' -Installer -Functions 'Invoke-Program' -ArgumentList $msi, $choice.DeployID `
        -State @{ Sponsor = $choice.Sponsor; Step = 'Downloading latest LogMeIn installer' } -Work {
        param($State, $Msi, $DeployId)
        try {
            $State.CurlCode = Invoke-Program 'curl.exe' ('-sS --fail -L https://secure.logmein.com/logmein.msi -o "{0}"' -f $Msi)
            if ($State.CurlCode -ne 0) { return }
            $State.Step = "Installing LogMeIn for $($State.Sponsor)"
            $State.MsiCode = Invoke-Program 'msiexec.exe' ('/i "{0}" /quiet DEPLOYID={1} INSTALLMETHOD=5 FQDNDESC=1' -f $Msi, $DeployId)
        } finally {
            Remove-Item -LiteralPath $Msi -Force -ErrorAction SilentlyContinue
        }
    } -OnTick {
        param($Task)
        Set-StatusLabel $lmiStatus ('{0}... {1:mm\:ss}' -f $Task.State.Step, $Task.Watch.Elapsed) ''
    } -OnDone {
        param($Task)
        $s = $Task.State
        $script:lmiBusy = $false
        $combo.Enabled = ($sponsors.Count -gt 0)
        $btnLmi.Enabled = ($null -ne $combo.SelectedItem)
        Update-RemoteTab
        if ($Task.Error) { Show-Message "Unexpected error:`n$($Task.Error)" 'Error'; return }
        Write-Log ("LogMeIn: curl exit code {0}, msiexec exit code {1} ({2:mm\:ss})" -f $s.CurlCode, $s.MsiCode, $Task.Watch.Elapsed)
        if ($s.CurlCode -ne 0) {
            Show-Message "Download failed (curl exit code $($s.CurlCode)). Check the network connection and try again." 'Error'
            return
        }
        switch ($s.MsiCode) {
            0       { Show-Message "All done! LogMeIn installed for $($s.Sponsor)." 'Information' }
            { $_ -in 1641, 3010 } { Show-Message "LogMeIn installed for $($s.Sponsor). A reboot is required to finish." 'Information' }
            1618    { Show-Message 'Installation failed: another installation is already running (msiexec exit code 1618). Wait for it to finish and try again.' 'Error' }
            default { Show-Message "Installation failed (msiexec exit code $($s.MsiCode))." 'Error' }
        }
    })
})

# --- Resolve MDM ---
$grpMdm = New-Section $tabRemote 'Resolve MDM' 148 62

$mdmStatus = New-Object System.Windows.Forms.Label
$mdmStatus.Location = New-Object System.Drawing.Point(0, 33)
$mdmStatus.Size     = New-Object System.Drawing.Size(476, 18)
$mdmStatus.AutoEllipsis = $true
$grpMdm.Controls.Add($mdmStatus)

$btnMdm = New-Button $grpMdm 'Enroll' 486 27 -Primary

# Enrollment runs in the background; afterwards Windows takes a minute or two to register the device, so the
# status is polled until it shows Enrolled (or $MdmWaitMinutes pass).
$script:MdmWaitMinutes = 3
$script:mdmBusy = $false

$btnMdm.Add_Click({
    $ppkg = Find-ScriptsFile $script:MdmPackage
    if (-not $ppkg) { return }
    if (-not (Test-InstallerFree)) { return }
    $script:mdmBusy = $true
    $btnMdm.Enabled = $false
    Write-Log "Enrolling in Resolve MDM with $ppkg"
    [void](Start-BackgroundTask -Name 'Resolve MDM enrollment' -Installer -ArgumentList $ppkg -Work {
        param($State, $Path)
        Install-ProvisioningPackage -PackagePath $Path -QuietInstall -ErrorAction Stop | Out-Null
    } -OnTick {
        param($Task)
        Set-StatusLabel $mdmStatus ('Enrolling in Resolve MDM... {0:mm\:ss}' -f $Task.Watch.Elapsed) ''
    } -OnDone {
        param($Task)
        if ($Task.Error) {
            $script:mdmBusy = $false
            Update-RemoteTab
            Show-Message "Resolve MDM enrollment failed:`n$($Task.Error)" 'Error'
            return
        }
        Write-Log 'Resolve MDM package installed; waiting for Windows to finish enrollment'
        Wait-MdmEnrolled
    })
})

function Wait-MdmEnrolled {
    [void](Start-BackgroundTask -ArgumentList $script:MdmWaitMinutes -Functions 'Test-ResolveMdmEnrolled' -Work {
        param($State, $Minutes)
        $deadline = (Get-Date).AddMinutes($Minutes)
        while (-not (Test-ResolveMdmEnrolled) -and (Get-Date) -lt $deadline) { Start-Sleep -Seconds 5 }
    } -OnTick {
        param($Task)
        Set-StatusLabel $mdmStatus ('Waiting for Windows to finish enrollment... {0:mm\:ss}' -f $Task.Watch.Elapsed) ''
    } -OnDone {
        param($Task)
        $script:mdmBusy = $false
        Update-RemoteTab
        if (Test-ResolveMdmEnrolled) { Write-Log 'Enrolled in Resolve MDM'; return }
        Set-StatusLabel $mdmStatus "Not enrolled yet after $script:MdmWaitMinutes minutes. Check again later." 'Warn'
        Write-Log "Resolve MDM still not enrolled after $script:MdmWaitMinutes minutes" 'WARN'
    })
}

function Update-RemoteTab {
    if (-not $script:lmiBusy) {
        if (Test-LogMeInInstalled) { Set-StatusLabel $lmiStatus 'LogMeIn is installed.' 'Good' }
        else                       { Set-StatusLabel $lmiStatus 'LogMeIn is not installed.' 'Bad' }
    }

    if ($script:mdmBusy) { return }
    $enrolled = Test-ResolveMdmEnrolled
    $ppkg = Find-ScriptsFile $script:MdmPackage
    if ($enrolled)  { Set-StatusLabel $mdmStatus 'Enrolled in Resolve MDM.' 'Good' }
    elseif ($ppkg)  { Set-StatusLabel $mdmStatus 'Not enrolled.' 'Bad' }
    else            { Set-StatusLabel $mdmStatus 'Not enrolled. Provisioning.ppkg not found in the Scripts folder.' 'Bad' }
    $btnMdm.Enabled = (-not $enrolled) -and [bool]$ppkg
}

# --- BitLocker ---
$grpBitLocker = New-Section $tabRemote 'BitLocker encryption status' 224 62

$bitLockerInfo = New-Object System.Windows.Forms.Label
$bitLockerInfo.Location = New-Object System.Drawing.Point(0, 33)
$bitLockerInfo.Size     = New-Object System.Drawing.Size(476, 18)
$grpBitLocker.Controls.Add($bitLockerInfo)

$btnBitLocker = New-Button $grpBitLocker 'Refresh' 486 27

# While the drive is encrypting or decrypting, the percentage refreshes every 10 seconds on this tab.
$bitLockerTimer = New-Object System.Windows.Forms.Timer
$bitLockerTimer.Interval = 10000

function Update-BitLockerInfo {
    $status = Get-BitLockerSummary
    Set-StatusLabel $bitLockerInfo "Drive ${env:SystemDrive} $status" (Get-BitLockerState $status)
    $bitLockerTimer.Enabled = ($status -match '^(Encrypting|Decrypting)') -and ($tabs.SelectedTab -eq $tabRemote)
}

$btnBitLocker.Add_Click({ Update-BitLockerInfo })
$bitLockerTimer.Add_Tick({ Update-BitLockerInfo })

$tabs.Add_SelectedIndexChanged({
    if ($tabs.SelectedTab -eq $tabRemote) { Update-RemoteTab; Update-BitLockerInfo }
    else { $bitLockerTimer.Enabled = $false }
})
