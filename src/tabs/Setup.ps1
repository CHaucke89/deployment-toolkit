# Tab: Setup (site profile and what it still needs on this computer; lib\SiteProfile.ps1)

$tabSetup = New-Page 'Setup' 0xE9D5

$grpProfile = New-Section $tabSetup 'Site profile' 14 84

$profileInfo     = New-Label $grpProfile '' 0 21 '' 308 36 -Ellipsis
$profileProblems = New-Label $grpProfile '' 0 60 '' $script:PageWidth -Ellipsis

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
$script:TimeZoneIds = @($script:TimeZones | ForEach-Object { $_.Id })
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
    # The name after a pending rename, so the same file is found again after the restart.
    $pendingName = (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ComputerName').ComputerName
    $State.Found = 0
    if (-not $path) {
        $found = @(Find-SiteProfile $ToolkitDir @(Get-UsbDriveRoots) $pendingName)
        $State.Found = $found.Count
        if ($found.Count -eq 1) { $path = $found[0] }
    }
    $State.Path = $path
    if ($path) { $State.Json = [System.IO.File]::ReadAllText($path) }
    $State.Serial = (Get-MachineInfo).ServiceTag
    $tasks = Get-HelperTaskStates @($HelperScripts | ForEach-Object { $_.Task })
    $scripts = @{}
    foreach ($s in $HelperScripts) { $scripts[$s.Name] = $tasks[$s.Task] }
    $State.Facts = @{
        Photographer   = Get-PhotographerPassword
        TimeZone       = (Get-TimeZone).Id
        # The name after the next restart, so a rename still waiting for one counts as done.
        ComputerName   = $pendingName
        RunningName    = $env:COMPUTERNAME
        LogMeIn        = Test-LogMeInInstalled
        ResolveMdm     = Test-ResolveMdmEnrolled
        CaptureSources = @(Get-CaptureSourceFolders (Get-CaptureUninstallEntries))
        Users          = @(Get-LocalUser | ForEach-Object { $_.Name })
        Scripts        = $scripts
    }
}

function Add-StepRow([string]$Step, [string]$Target, [string]$Status, [string]$State) {
    Add-ListRow $stepView @($Step, $Target, $Status) $State
}

# Refresh, Load Profile and New Profile wait while the profile is checked or the steps run.
function Set-SetupProfileButtons([bool]$Enabled) {
    foreach ($b in $btnSetupRefresh, $btnLoadProfile, $btnNewProfile) { $b.Enabled = $Enabled }
}

function Update-Setup {
    if ((Test-TaskRunning $script:setupTask) -or (Test-TaskRunning $script:setupRun)) { return }
    Set-SetupProfileButtons $false
    foreach ($b in $btnRunAll, $btnRunStep, $btnEditProfile, $btnGoToStep) { $b.Enabled = $false }
    $script:setupStale = $false
    $script:SetupLoadedPath = $null
    $stepView.Items.Clear()
    Add-StepRow 'Checking...' 'Looking for a site profile...' '' ''
    $script:setupTask = Start-BackgroundTask -Work $setupWork -ArgumentList $script:SetupProfilePath, $scriptDir `
        -Functions 'Find-SiteProfile', 'Split-StudyComputerName', 'Get-UsbDriveRoots', 'Get-MachineInfo', 'Get-HelperTaskStates', 'Test-LogMeInInstalled',
            'Get-UninstallEntries', 'Test-ResolveMdmEnrolled', 'Get-CaptureUninstallEntries', 'Get-CaptureSourceFolders', 'Get-PhotographerPassword' `
        -Variables 'HelperScripts', 'SiteProfileName', 'PhotographerPassFile' -OnDone {
            param($Task)
            # Only this check may carry on a restarted Run All, even if it finds no profile.
            $resume = $script:SetupResume
            $script:SetupResume = $false
            Set-SetupProfileButtons $true
            $stepView.Items.Clear()
            Set-StatusLabel $profileProblems '' ''
            $script:LabelTip.SetToolTip($profileProblems, '')
            $script:SetupSteps = @()
            if ($Task.Error) {
                Set-StatusLabel $profileInfo "Could not read the site profile: $($Task.Error)" 'Bad'
                Write-Log "Setup check failed: $($Task.Error)" 'ERROR'
                return
            }
            $s = $Task.State
            if (-not $s.Path -and $s.Found -gt 1) {
                Set-StatusLabel $profileInfo "$($s.Found) site profiles next to the toolkit or on a USB drive." 'Warn'
                Add-StepRow 'Several profiles' 'Click Load Profile... to pick this computer''s.' '' ''
                return
            }
            if (-not $s.Path) {
                Set-StatusLabel $profileInfo 'No site profile next to the toolkit or on a USB drive.' ''
                Add-StepRow 'No profile' 'Click Load Profile... to pick one.' '' ''
                return
            }
            $parsed = ConvertFrom-SiteProfile $s.Json $s.Serial $script:TimeZoneIds @($sponsors | ForEach-Object { $_.Sponsor }) `
                @($script:HelperScripts | ForEach-Object { $_.Name })
            $problems = @($parsed.Problems)
            if (-not $parsed.Profile) {
                Set-StatusLabel $profileInfo "Can't use $($s.Path)" 'Bad'
                $script:LabelTip.SetToolTip($profileInfo, $s.Path)
                Set-StatusLabel $profileProblems $problems[0] 'Bad'
                $script:LabelTip.SetToolTip($profileProblems, $problems[0])
                Write-Log "Site profile $($s.Path) not used: $($problems[0])" 'WARN'
                return
            }
            $script:SetupLoadedPath = $s.Path
            $btnEditProfile.Enabled = $true
            $site = if ($parsed.Profile.Site) { "Site $($parsed.Profile.Site)" } else { 'Site profile' }
            Set-StatusLabel $profileInfo ('{0}    ({1})' -f $site, $s.Path) 'Good'
            $script:LabelTip.SetToolTip($profileInfo, $s.Path)
            if ($problems.Count) {
                $noun = if ($problems.Count -eq 1) { 'problem' } else { 'problems' }
                Set-StatusLabel $profileProblems ('{0} {1} in the profile: {2}' -f $problems.Count, $noun, $problems[0]) 'Warn'
                $script:LabelTip.SetToolTip($profileProblems, ($problems -join "`n"))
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
    if ($step) { [void](Select-Page $step.Page) }
}

$stepView.Add_SelectedIndexChanged({
    $selected = ($null -ne (Get-SelectedStep))
    $btnGoToStep.Enabled = $selected
    $btnRunStep.Enabled = $selected -and -not $script:setupStale -and -not (Test-TaskRunning $script:setupRun)
})
$stepView.Add_DoubleClick({ Open-StepPage })
$btnGoToStep.Add_Click({ Open-StepPage })
$btnSetupRefresh.Add_Click({ Update-Setup })

# The profile's passwords, which the log writes as ****.
function Get-SetupSecrets {
    return @($script:SetupSteps | Where-Object { $_.Kind -eq 'Photographer' } | ForEach-Object { $_.Target })
}

# Runs the steps at $Indexes on one background task (lib\SetupRun.ps1), stopping at the first that fails.
# -All marks a Run All, which may restart the computer mid-run and carry on after sign-in.
function Start-SetupRun([int[]]$Indexes, [switch]$All) {
    if (-not (Test-InstallerFree)) { return }
    $steps = @($Indexes | ForEach-Object { $script:SetupSteps[$_] })
    $sponsorIds = @{}
    foreach ($s in $sponsors) { $sponsorIds[$s.Sponsor] = $s.DeployID }
    $context = @{ Sponsors = $sponsorIds; SilentArgs = $SilentArgs }
    Set-SetupProfileButtons $false
    foreach ($b in $btnRunAll, $btnRunStep, $btnEditProfile) { $b.Enabled = $false }
    Write-Log "Setup: running $(($steps | ForEach-Object { "$($_.Step) $($_.Target)" }) -join '; ')" 'INFO' (Get-SetupSecrets)
    $script:setupRun = Start-BackgroundTask -Name 'Setup run' -Installer -ArgumentList $steps, $context `
        -State @{ Current = -1; Results = @{}; Restart = $false; Reboot = $false; All = [bool]$All; Indexes = $Indexes; Steps = $steps; Shown = @{}
            TrainerLogin = $null; Offered = $false; Offering = $false } -Work {
        param($State, $Steps, $Context)
        # Looking for USB drives takes a second or two, so it happens here instead of on the window's thread.
        $Context.InstallerRoots = @(@(Get-UsbDriveRoots) + @($scriptDir))
        Invoke-SetupSteps $State $Steps $Context
    } -Functions 'Invoke-SetupSteps', 'Invoke-SetupStep', 'New-StepResult', 'Get-ExitResult', 'Find-InstallerFolder', 'Invoke-Program',
        'Find-ScriptsFile', 'Get-HelperTaskState', 'Get-HelperTaskStates', 'Set-HelperTaskEnabled', 'New-SiteUser', 'Set-UserPasswordExpired',
        'Test-ResolveMdmEnrolled', 'Wait-ResolveMdmEnrolled', 'Sync-WindowsTime', 'Install-LogMeIn', 'Get-UsbDriveRoots',
        'Set-PhotographerPassword', 'Save-PhotographerPassword' `
      -Variables 'PhotographerPassFile', 'scriptDir', 'MdmPackage', 'MdmWaitMinutes', 'DefaultUserPassword', 'SiteUserGroup', 'HelperScripts' `
      -OnTick {
        param($Task)
        Show-SetupRunProgress $Task
        Show-CaptureOffer $Task
    } -OnDone {
        param($Task)
        Show-SetupRunProgress $Task
        # The run can end while the Capture offer is still open; Show-CaptureOffer finishes up once it is answered.
        if (-not $Task.State.Offering) { Complete-SetupRun $Task }
    }
}

# Offers to open Capture as soon as its last installer is done, while the steps after it keep running.
function Show-CaptureOffer($Task) {
    $s = $Task.State
    if ($s.Offered -or $s.Results.Count -ge $s.Steps.Count -or -not (Test-CaptureReady $s $s.Steps)) { return }
    $s.Offered = $true
    $s.Offering = $true
    $open = Confirm-Message ("Capture is installed. Setup is still running the remaining steps.$(Format-TrainerCopied $s.TrainerLogin)" +
        "`n`nOpen Capture and fill in the trainer login now?") 'Information'
    $s.Offering = $false
    if ($open) { Start-CaptureSignIn }
    if ($Task.Done) { Complete-SetupRun $Task }
}

# Reports how a finished run went, restarts if a step asked for it, and checks the steps again.
function Complete-SetupRun($Task) {
    $s = $Task.State
    Set-SetupProfileButtons $true
    $btnEditProfile.Enabled = [bool]$script:SetupLoadedPath
    Update-TimeInfo
    Update-PhotoLabel
    for ($i = 0; $i -lt $s.Indexes.Count; $i++) {
        $step = $script:SetupSteps[$s.Indexes[$i]]
        if ($step.Kind -eq 'ComputerName' -and $s.Results[$i].Ok) { Show-PendingRename $step.Target }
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
    } else {
        $noun = if ($s.Results.Count -eq 1) { 'step' } else { 'steps' }
        $text = "Setup finished: $($s.Results.Count) $noun done."
        $icon = 'Information'
    }
    if (-not $s.Offered) { $text += Format-TrainerCopied $s.TrainerLogin }
    if (-not $s.Offered -and (Test-CaptureReady $s $s.Steps)) {
        Write-Log $text (Get-LogLevel $icon) (Get-SetupSecrets)
        if (Confirm-Message "$text`n`nOpen Capture and fill in the trainer login now?" $icon) { Start-CaptureSignIn }
    } else { Show-Message $text $icon (Get-SetupSecrets) }
    if ($s.Restart -and (Confirm-Message "A restart is needed to finish. Restart now?`nThe toolkit opens again on this page.") -and
        (Restart-AndReopen 'Setup')) { return }
    # After a failure the rows keep showing what happened; running again waits for Refresh to recheck them.
    if ($failed.Count -or $Task.Error) { $script:setupStale = $true; return }
    Update-Setup
}

# Marks the running step and each finished one in the list (and the log, once each).
function Show-SetupRunProgress($Task) {
    $s = $Task.State
    for ($i = 0; $i -lt $s.Indexes.Count; $i++) {
        $row = $s.Indexes[$i]
        $item = $stepView.Items[$row]
        $step = $script:SetupSteps[$row]
        $r = $s.Results[$i]
        if ($r) {
            if ($s.Shown[$i]) { continue }
            $s.Shown[$i] = $true
            Write-Log "Setup: $($step.Step) $($step.Target): $($r.Text)" $(if ($r.Ok) { 'INFO' } else { 'WARN' }) (Get-SetupSecrets)
            $text = $r.Text
            if ($step.Kind -eq 'Capture' -and $r.Ok) {
                $s.TrainerLogin = Copy-TrainerLogin
                if ($s.TrainerLogin) { $text += '; trainer login copied' }
            }
            $item.SubItems[1].Text = '{0}  -  {1}' -f $step.Target, $text
            $item.SubItems[2].Text = if ($r.Ok) { 'DONE' } else { 'FAILED' }
            $item.Tag = if ($r.Ok) { 'Good' } else { 'Bad' }
        } elseif ($i -eq $s.Current) {
            $item.SubItems[2].Text = 'RUNNING'
            $item.Tag = 'Warn'
            $item.SubItems[1].Text = '{0}  -  {1:mm\:ss}' -f $step.Target, $Task.Watch.Elapsed
        } else { continue }
        # Only the rows that changed are repainted, not the whole owner-drawn list on every tick.
        $stepView.RedrawItems($row, $row, $false)
    }
}

$btnRunAll.Add_Click({
    $todo = @(Get-SetupTodo)
    if (-not $todo.Count) { return }
    $noun = if ($todo.Count -eq 1) { 'step' } else { 'steps' }
    $text = "Run $($todo.Count) $noun now? Installs run one after another and can take a while.`nSteps already done are skipped."
    if (@($todo | Where-Object { $script:SetupSteps[$_].Kind -eq 'Restart' }).Count) {
        $text += "`n`nThe computer restarts after the rename. Sign in again and Setup carries on by itself."
    }
    if (Confirm-Message $text) { Start-SetupRun $todo -All }
})
$btnRunStep.Add_Click({
    $i = $stepView.SelectedIndices[0]
    $step = Get-SelectedStep
    if (-not $step) { return }
    if ($step.Done -eq $true -and -not (Confirm-Message "$($step.Step) is already done. Run it again?")) { return }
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
