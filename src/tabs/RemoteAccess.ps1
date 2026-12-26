$tabRemote = New-Page 'Remote Access' 0xE8AF

$grpLmi = New-Section $tabRemote 'LogMeIn' 14 124

$sponsors = @(Get-Sponsors $CsvPath $EmbeddedCsv)

$lmiStatus = New-Label $grpLmi '' 0 27

[void](New-Label $grpLmi 'Select the sponsor to install LogMeIn for:' 0 51 'Dim')

$combo = New-ComboBox $grpLmi 0 73 476
$combo.DisplayMember = 'Sponsor'
foreach ($s in $sponsors) { [void]$combo.Items.Add($s) }

$btnLmi = New-Button $grpLmi 'Install LogMeIn' 486 71 -Primary
$btnLmi.Enabled = $false

if ($sponsors.Count -eq 0) {
    $combo.Enabled = $false
    $lmiNote = New-Label $grpLmi '' 0 102 '' $script:PageWidth -Ellipsis
    Set-StatusLabel $lmiNote 'No sponsors found. Put sponsors.csv next to DeployToolkit.exe and restart the toolkit.' 'Bad'
    $script:LabelTip.SetToolTip($lmiNote, "Looked for $CsvPath")
}

$combo.Add_SelectedIndexChanged({ $btnLmi.Enabled = ($null -ne $combo.SelectedItem) })

$script:lmiBusy = $false
$btnLmi.Add_Click({
    $choice = $combo.SelectedItem
    if ($null -eq $choice) { return }
    if (-not (Test-InstallerFree)) { return }
    if ((Test-LogMeInInstalled) -and -not (Confirm-Message "LogMeIn is already installed. Install it again for $($choice.Sponsor)?")) { return }

    $script:lmiBusy = $true
    $btnLmi.Enabled = $false
    $combo.Enabled = $false
    Write-Log "Installing LogMeIn for $($choice.Sponsor)"
    [void](Start-BackgroundTask -Name 'LogMeIn install' -Installer -Functions 'Invoke-Program', 'Install-LogMeIn' -ArgumentList $choice.DeployID `
        -State @{ Sponsor = $choice.Sponsor; Installing = $false } -Work {
        param($State, $DeployId)
        $State.Codes = Install-LogMeIn $DeployId $State
    } -OnTick {
        param($Task)
        $step = if ($Task.State.Installing) { "Installing LogMeIn for $($Task.State.Sponsor)" } else { 'Downloading latest LogMeIn installer' }
        Set-StatusLabel $lmiStatus ('{0}... {1:mm\:ss}' -f $step, $Task.Watch.Elapsed) ''
    } -OnDone {
        param($Task)
        $s = $Task.State
        $script:lmiBusy = $false
        $combo.Enabled = ($sponsors.Count -gt 0)
        $btnLmi.Enabled = ($null -ne $combo.SelectedItem)
        Update-RemoteTab
        if ($Task.Error) { Show-Message "Unexpected error:`n$($Task.Error)" 'Error'; return }
        Write-Log ("LogMeIn: curl exit code {0}, msiexec exit code {1} ({2:mm\:ss})" -f $s.Codes.Curl, $s.Codes.Msi, $Task.Watch.Elapsed)
        if ($s.Codes.Curl -ne 0) {
            Show-Message "Download failed (curl exit code $($s.Codes.Curl)). Check the network connection and try again." 'Error'
            return
        }
        $r = Get-ExitResult $s.Codes.Msi
        if (-not $r.Ok)    { Show-Message "LogMeIn installation failed (msiexec): $($r.Text)." 'Error' }
        elseif ($r.Restart) { Show-Message "LogMeIn installed for $($s.Sponsor). Restart to finish." 'Information' }
        else               { Show-Message "LogMeIn installed for $($s.Sponsor)." 'Information' }
    })
})

$grpMdm = New-Section $tabRemote 'Resolve MDM' 148 62
$mdmStatus = New-Label $grpMdm '' 0 33 '' 476 -Ellipsis
$btnMdm = New-Button $grpMdm 'Enroll' 486 27 -Primary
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

# After the package installs, Windows takes a minute or two to register the device, so the status is polled until
# it shows Enrolled (or $MdmWaitMinutes pass).
function Wait-MdmEnrolled {
    [void](Start-BackgroundTask -ArgumentList $script:MdmWaitMinutes -Functions 'Test-ResolveMdmEnrolled', 'Wait-ResolveMdmEnrolled' -Work {
        param($State, $Minutes)
        $State.Enrolled = Wait-ResolveMdmEnrolled $Minutes
    } -OnTick {
        param($Task)
        Set-StatusLabel $mdmStatus ('Waiting for Windows to finish enrollment... {0:mm\:ss}' -f $Task.Watch.Elapsed) ''
    } -OnDone {
        param($Task)
        $script:mdmBusy = $false
        Update-RemoteTab
        if ($Task.State.Enrolled) { Write-Log 'Enrolled in Resolve MDM'; return }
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

$grpBitLocker = New-Section $tabRemote 'BitLocker encryption status' 224 62
$bitLockerInfo = New-Label $grpBitLocker '' 0 33 '' 476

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
