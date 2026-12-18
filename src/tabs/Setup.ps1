# Tab: Setup (site profile and what it still needs on this computer; lib\SiteProfile.ps1)

$tabSetup = New-Page 'Setup' 0xE9D5

$grpProfile = New-Section $tabSetup 'Site profile' 14 84

$profileInfo = New-Object System.Windows.Forms.Label
$profileInfo.Location = New-Object System.Drawing.Point(0, 30)
$profileInfo.Size     = New-Object System.Drawing.Size(308, 18)
$profileInfo.AutoEllipsis = $true
$grpProfile.Controls.Add($profileInfo)

$profileProblems = New-Object System.Windows.Forms.Label
$profileProblems.Location = New-Object System.Drawing.Point(0, 60)
$profileProblems.Size     = New-Object System.Drawing.Size($script:PageWidth, 18)
$profileProblems.AutoEllipsis = $true
$grpProfile.Controls.Add($profileProblems)
$profileTip = New-Object System.Windows.Forms.ToolTip

$btnNewProfile  = New-Button $grpProfile 'New Profile' 318 24 96
$btnEditProfile = New-Button $grpProfile 'Edit Profile' 420 24 96
$btnEditProfile.Enabled = $false
$btnLoadProfile = New-Button $grpProfile 'Load Profile...' 522 24 96

$grpSteps = New-Section $tabSetup 'Steps' 110 366
$stepView = New-ListView $grpSteps 340 @(@('Step', 170), @('Target', 340), @('Status', 90))
Set-Role $stepView 'Status'

$btnSetupRefresh = New-Button $tabSetup 'Refresh' 20 488 110
$btnGoToStep     = New-Button $tabSetup 'Go to Page' 138 488 110
$btnGoToStep.Enabled = $false
$btnRunStep      = New-Button $tabSetup 'Run Step' 256 488 110
$btnRunStep.Enabled = $false
$btnRunAll       = New-Button $tabSetup 'Run All' 506 488 -Primary
$btnRunAll.Enabled = $false

$script:SetupSteps = @()
$script:SetupProfilePath = $null   # picked with Load Profile...; otherwise Find-SiteProfile looks for one
$script:TimeZoneIds = @(Get-TimeZone -ListAvailable | ForEach-Object { $_.Id })
# Run All restarted the computer mid-run: load its profile and carry on once the steps are checked.
$script:SetupResume = $false
$resumePath = Read-SetupResume
if ($resumePath) { $script:SetupProfilePath = $resumePath; $script:SetupResume = $true }

# Finds and reads the profile and what this computer already has; Get-LocalUser and the task list can take a few seconds.
$setupWork = {
    param($State, $Chosen, $ToolkitDir)
    # A drive letter can change across a restart, so a profile that is gone is looked for again.
    $path = $Chosen
    if ($path -and -not (Test-Path -LiteralPath $path)) { $path = $null }
    if (-not $path) { $path = Find-SiteProfile $ToolkitDir @(Get-UsbDriveRoots) }
    $State.Path = $path
    if ($path) { $State.Json = [System.IO.File]::ReadAllText($path) }
    $State.Serial = (Get-MachineInfo).ServiceTag
    $scripts = @{}
    foreach ($s in $HelperScripts) { $scripts[$s.Name] = Get-HelperTaskState $s.Task }
    $State.Facts = @{
        Photographer   = Get-PhotographerPassword
        TimeZone       = (Get-TimeZone).Id
        # The name after the next restart, so a rename still waiting for one counts as done.
        ComputerName   = (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ComputerName').ComputerName
        RunningName    = $env:COMPUTERNAME
        LogMeIn        = Test-LogMeInInstalled
        ResolveMdm     = Test-ResolveMdmEnrolled
        CaptureSources = @(Get-CaptureUninstallEntries | Where-Object { $_.Source } | ForEach-Object { Split-Path -Leaf $_.Source.TrimEnd('\') })
        Users          = @(Get-LocalUser | ForEach-Object { $_.Name })
        Scripts        = $scripts
    }
}

function Add-StepRow([string]$Step, [string]$Target, [string]$Status, [string]$State) {
    $item = New-Object System.Windows.Forms.ListViewItem($Step)
    [void]$item.SubItems.Add($Target)
    [void]$item.SubItems.Add($Status)
    $item.Tag = $State
    [void]$stepView.Items.Add($item)
}

function Update-Setup {
    if ($script:setupTask -and -not $script:setupTask.Done) { return }
    if ($script:setupRun -and -not $script:setupRun.Done) { return }
    $btnRunAll.Enabled = $false
    $btnRunStep.Enabled = $false
    $script:setupStale = $false
    $btnSetupRefresh.Enabled = $false
    $btnLoadProfile.Enabled = $false
    $btnNewProfile.Enabled = $false
    $btnEditProfile.Enabled = $false
    $btnGoToStep.Enabled = $false
    $script:SetupLoadedPath = $null
    $stepView.Items.Clear()
    Add-StepRow 'Checking...' 'Looking for a site profile...' '' ''
    $script:setupTask = Start-BackgroundTask -Work $setupWork -ArgumentList $script:SetupProfilePath, $scriptDir `
        -Functions 'Find-SiteProfile', 'Get-UsbDriveRoots', 'Get-MachineInfo', 'Get-HelperTaskState', 'Test-LogMeInInstalled',
            'Test-ResolveMdmEnrolled', 'Get-CaptureUninstallEntries', 'Get-PhotographerPassword' `
        -Variables 'HelperScripts', 'SiteProfileName', 'PhotographerPassFile' -OnDone {
            param($Task)
            # Only this check may carry on a restarted Run All, even if it finds no profile.
            $resume = $script:SetupResume
            $script:SetupResume = $false
            $btnSetupRefresh.Enabled = $true
            $btnLoadProfile.Enabled = $true
            $btnNewProfile.Enabled = $true
            $stepView.Items.Clear()
            Set-StatusLabel $profileProblems '' ''
            $profileTip.SetToolTip($profileProblems, '')
            $script:SetupSteps = @()
            if ($Task.Error) {
                Set-StatusLabel $profileInfo "Could not read the site profile: $($Task.Error)" 'Bad'
                Write-Log "Setup check failed: $($Task.Error)" 'ERROR'
                return
            }
            $s = $Task.State
            if (-not $s.Path) {
                Set-StatusLabel $profileInfo "No $script:SiteProfileName next to the toolkit or on a USB drive." ''
                Add-StepRow 'No profile' 'Click Load Profile... to pick one.' '' ''
                return
            }
            $parsed = ConvertFrom-SiteProfile $s.Json $s.Serial $script:TimeZoneIds @($sponsors | ForEach-Object { $_.Sponsor }) `
                @($script:HelperScripts | ForEach-Object { $_.Name })
            $problems = @($parsed.Problems)
            if (-not $parsed.Profile) {
                Set-StatusLabel $profileInfo "Can't use $($s.Path)" 'Bad'
                $profileTip.SetToolTip($profileInfo, $s.Path)
                Set-StatusLabel $profileProblems $problems[0] 'Bad'
                $profileTip.SetToolTip($profileProblems, $problems[0])
                Write-Log "Site profile $($s.Path) not used: $($problems[0])" 'WARN'
                return
            }
            $script:SetupLoadedPath = $s.Path
            $btnEditProfile.Enabled = $true
            $site = if ($parsed.Profile.Site) { "Site $($parsed.Profile.Site)" } else { 'Site profile' }
            Set-StatusLabel $profileInfo ('{0}    ({1})' -f $site, $s.Path) 'Good'
            $profileTip.SetToolTip($profileInfo, $s.Path)
            if ($problems.Count) {
                $noun = if ($problems.Count -eq 1) { 'problem' } else { 'problems' }
                Set-StatusLabel $profileProblems ('{0} {1} in the profile: {2}' -f $problems.Count, $noun, $problems[0]) 'Warn'
                $profileTip.SetToolTip($profileProblems, ($problems -join "`n"))
                Write-Log "Site profile $($s.Path): $($problems -join '; ')" 'WARN'
            }
            $script:SetupSteps = @(Get-SetupSteps $parsed.Profile $s.Facts)
            if (-not $script:SetupSteps.Count) { Add-StepRow 'Nothing to do' 'The profile asks for no steps.' '' '' }
            foreach ($step in $script:SetupSteps) {
                if ($null -eq $step.Done) { Add-StepRow $step.Step $step.Target '' '' }
                elseif ($step.Done) { Add-StepRow $step.Step $step.Target 'DONE' 'Good' }
                else { Add-StepRow $step.Step $step.Target 'TO DO' 'Warn' }
            }
            $btnRunAll.Enabled = @(Get-SetupTodo).Count -gt 0
            $btnRunStep.Enabled = ($null -ne (Get-SelectedStep))
            if ($resume) { Resume-SetupRun }
        }
}

# Indexes of the steps not done yet, from $From on.
function Get-SetupTodo([int]$From = 0) {
    return @(for ($i = $From; $i -lt $script:SetupSteps.Count; $i++) { if ($script:SetupSteps[$i].Done -ne $true) { $i } })
}

# After Run All's restart: runs what is left after the Restart step, unless the restart didn't finish the rename.
function Resume-SetupRun {
    $kinds = @($script:SetupSteps | ForEach-Object { $_.Kind })
    $at = [array]::IndexOf($kinds, 'Restart')
    if ($at -ge 0 -and $script:SetupSteps[$at].Done -ne $true) {
        $name = $script:SetupSteps[[array]::IndexOf($kinds, 'ComputerName')].Target
        Show-Message "Setup did not carry on after the restart: Windows is not running as $name yet." 'Warning'
        return
    }
    $todo = @(Get-SetupTodo ($at + 1))
    Write-Log "Setup: continuing Run All after the restart ($($todo.Count) step(s) left)"
    if ($todo.Count) { Start-SetupRun $todo -All }
}

function Get-SelectedStep {
    if ($stepView.SelectedIndices.Count -eq 0) { return $null }
    $i = $stepView.SelectedIndices[0]
    if ($i -ge $script:SetupSteps.Count) { return $null }
    return $script:SetupSteps[$i]
}

function Open-StepPage {
    $step = Get-SelectedStep
    if (-not $step) { return }
    $page = $tabs.TabPages | Where-Object { $_.Text -eq $step.Page } | Select-Object -First 1
    if ($page) { $tabs.SelectedTab = $page }
}

$stepView.Add_SelectedIndexChanged({
    $selected = ($null -ne (Get-SelectedStep))
    $btnGoToStep.Enabled = $selected
    $btnRunStep.Enabled = $selected -and -not $script:setupStale -and -not ($script:setupRun -and -not $script:setupRun.Done)
})
$stepView.Add_DoubleClick({ Open-StepPage })
$btnGoToStep.Add_Click({ Open-StepPage })
$btnSetupRefresh.Add_Click({ Update-Setup })

# The profile's passwords, which the log writes as ****.
function Get-SetupSecrets {
    return @($script:SetupSteps | Where-Object { $_.Kind -eq 'Photographer' } | ForEach-Object { $_.Target })
}

# Runs the steps at $Indexes (into $script:SetupSteps) one after another on one background task (lib\SetupRun.ps1),
# stopping at the first that fails. Each row shows its result; a restart is offered at the end if any step needs one.
# -All marks a Run All, which may restart the computer mid-run and carry on after sign-in.
function Start-SetupRun([int[]]$Indexes, [switch]$All) {
    if (-not (Test-InstallerFree)) { return }
    $steps = @($Indexes | ForEach-Object { $script:SetupSteps[$_] })
    $sponsorIds = @{}
    foreach ($s in $sponsors) { $sponsorIds[$s.Sponsor] = $s.DeployID }
    $context = @{ Sponsors = $sponsorIds; SilentArgs = $SilentArgs; InstallerRoots = @(@(Get-UsbDriveRoots) + @($scriptDir)) }
    foreach ($b in $btnRunAll, $btnRunStep, $btnSetupRefresh, $btnLoadProfile, $btnNewProfile, $btnEditProfile) { $b.Enabled = $false }
    Write-Log "Setup: running $(($steps | ForEach-Object { "$($_.Step) $($_.Target)" }) -join '; ')" 'INFO' (Get-SetupSecrets)
    $script:setupRun = Start-BackgroundTask -Name 'Setup run' -Installer -ArgumentList $steps, $context `
        -State @{ Current = -1; Results = @{}; Restart = $false; Reboot = $false; All = [bool]$All; Indexes = $Indexes; Shown = @{} } -Work {
        param($State, $Steps, $Context)
        Invoke-SetupSteps $State $Steps $Context
    } -Functions 'Invoke-SetupSteps', 'Invoke-SetupStep', 'New-StepResult', 'Get-ExitResult', 'Find-InstallerFolder', 'Invoke-Program',
        'Find-ScriptsFile', 'Get-HelperTaskState', 'Set-HelperTaskEnabled', 'New-SiteUser', 'Set-UserPasswordExpired', 'Test-ResolveMdmEnrolled',
        'Set-PhotographerPassword', 'Save-PhotographerPassword' `
      -Variables 'PhotographerPassFile', 'scriptDir', 'MdmPackage', 'MdmWaitMinutes', 'DefaultUserPassword', 'SiteUserGroup', 'HelperScripts' `
      -OnTick { param($Task) Show-SetupRunProgress $Task } -OnDone {
        param($Task)
        Show-SetupRunProgress $Task
        $s = $Task.State
        $btnSetupRefresh.Enabled = $true
        $btnLoadProfile.Enabled = $true
        $btnNewProfile.Enabled = $true
        $btnEditProfile.Enabled = [bool]$script:SetupLoadedPath
        Update-TimeInfo
        Update-PhotoLabel
        $renamed = @($s.Indexes | Where-Object { $script:SetupSteps[$_].Kind -eq 'ComputerName' })
        foreach ($i in 0..($s.Indexes.Count - 1)) {
            $r = $s.Results[$i]
            if ($r -and $r.Ok -and $renamed -contains $s.Indexes[$i]) { Show-PendingRename $script:SetupSteps[$s.Indexes[$i]].Target }
        }
        if ($s.Reboot) {
            # No message box here: the run carries on by itself after sign-in.
            if ($s.All) { Save-SetupResume $script:SetupLoadedPath }
            if (Restart-AndReopen 'Setup') { return }
            Clear-SetupResume
        }
        $failed = @($s.Results.Keys | Where-Object { -not $s.Results[$_].Ok })
        if ($Task.Error) { $text = "Setup stopped: $($Task.Error)"; $icon = 'Error' }
        elseif ($failed.Count) {
            $step = $script:SetupSteps[$s.Indexes[$failed[0]]]
            $text = "Setup stopped at $($step.Step) ($($step.Target)):`n$($s.Results[$failed[0]].Text)"
            $icon = 'Warning'
        } else { $text = "Setup finished: $($s.Results.Count) step(s) done."; $icon = 'Information' }
        Show-Message $text $icon (Get-SetupSecrets)
        if ($s.Restart) {
            $answer = [System.Windows.Forms.MessageBox]::Show($form,
                "A restart is needed to finish. Restart now?`nThe toolkit opens again on this page.", $appTitle, 'YesNo', 'Question')
            if ($answer -eq [System.Windows.Forms.DialogResult]::Yes -and (Restart-AndReopen 'Setup')) { return }
        }
        # After a failure the rows keep showing what happened; running again waits for Refresh to recheck them.
        if ($failed.Count -or $Task.Error) { $script:setupStale = $true; return }
        Update-Setup
    }
}

# Marks the running step and each finished one in the list (and the log, once each).
function Show-SetupRunProgress($Task) {
    $s = $Task.State
    for ($i = 0; $i -lt $s.Indexes.Count; $i++) {
        $item = $stepView.Items[$s.Indexes[$i]]
        $r = $s.Results[$i]
        if ($r) {
            if ($s.Shown[$i]) { continue }
            $s.Shown[$i] = $true
            $step = $script:SetupSteps[$s.Indexes[$i]]
            Write-Log "Setup: $($step.Step) $($step.Target): $($r.Text)" $(if ($r.Ok) { 'INFO' } else { 'WARN' }) (Get-SetupSecrets)
            $item.SubItems[1].Text = '{0}  -  {1}' -f $step.Target, $r.Text
            $item.SubItems[2].Text = if ($r.Ok) { 'DONE' } else { 'FAILED' }
            $item.Tag = if ($r.Ok) { 'Good' } else { 'Bad' }
        } elseif ($i -eq $s.Current) {
            $item.SubItems[2].Text = 'RUNNING'
            $item.Tag = 'Warn'
            $item.SubItems[1].Text = '{0}  -  {1:mm\:ss}' -f $script:SetupSteps[$s.Indexes[$i]].Target, $Task.Watch.Elapsed
        }
    }
    $stepView.Invalidate()
}

$btnRunAll.Add_Click({
    $todo = @(Get-SetupTodo)
    if (-not $todo.Count) { return }
    $text = "Run $($todo.Count) step(s) now? Installs run one after another and can take a while.`nSteps already done are skipped."
    if (@($todo | Where-Object { $script:SetupSteps[$_].Kind -eq 'Restart' }).Count) {
        $text += "`n`nThe computer restarts after the rename. Sign in again and Setup carries on by itself."
    }
    $answer = [System.Windows.Forms.MessageBox]::Show($form, $text, $appTitle, 'YesNo', 'Question')
    if ($answer -eq [System.Windows.Forms.DialogResult]::Yes) { Start-SetupRun $todo -All }
})
$btnRunStep.Add_Click({
    $i = $stepView.SelectedIndices[0]
    $step = Get-SelectedStep
    if (-not $step) { return }
    if ($step.Done -eq $true) {
        $answer = [System.Windows.Forms.MessageBox]::Show($form, "$($step.Step) is already done. Run it again?", $appTitle, 'YesNo', 'Question')
        if ($answer -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    }
    Start-SetupRun @($i)
})

$btnLoadProfile.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title  = 'Select the site profile'
    $dlg.Filter = 'Site profile (*.json)|*.json'
    if ($dlg.ShowDialog($form) -ne [System.Windows.Forms.DialogResult]::OK) { return }
    $script:SetupProfilePath = $dlg.FileName
    Write-Log "Site profile picked: $($dlg.FileName)"
    Update-Setup
})

# The editor (ui\ProfileEditor.ps1) saves where it is asked to; the page then uses that file.
function Open-ProfileEditor([string]$Path) {
    $saved = Show-ProfileEditor $Path
    if (-not $saved) { return }
    $script:SetupProfilePath = $saved
    Update-Setup
}
$btnNewProfile.Add_Click({ Open-ProfileEditor '' })
$btnEditProfile.Add_Click({ if ($script:SetupLoadedPath) { Open-ProfileEditor $script:SetupLoadedPath } })

$tabs.Add_SelectedIndexChanged({
    if ($tabs.SelectedTab -eq $tabSetup) { Update-Setup }
})
$form.Add_Load({ Update-Setup })
