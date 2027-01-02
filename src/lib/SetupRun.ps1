# Runs the Setup page's steps (lib\SiteProfile.ps1's Get-SetupSteps) without any UI, on a background task.
# Requires Status.ps1, Users.ps1 and Invoke-Program (ui\Background.ps1).

$script:MdmWaitMinutes = 3
$script:SetupResumeFile = Join-Path $script:DataDir 'setup-resume.json'

# Restart: a restart is needed at the end. Reboot: the run stops here and the window restarts the computer now.
function New-StepResult([bool]$Ok, [string]$Text, [bool]$Restart = $false, [bool]$Reboot = $false) {
    return [pscustomobject]@{ Ok = $Ok; Text = $Text; Restart = $Restart; Reboot = $Reboot }
}

# A note that Run All restarted the computer mid-run, so the Setup page carries on after the next sign-in.
function Save-SetupResume([string]$ProfilePath, [string]$File = $script:SetupResumeFile) {
    New-Item -ItemType Directory -Path (Split-Path -Parent $File) -Force | Out-Null
    @{ ProfilePath = $ProfilePath; Saved = (Get-Date).ToString('o') } | ConvertTo-Json | Set-Content -LiteralPath $File -Encoding UTF8
}

# The profile path from a note under $MaxHours old, or $null. The note is deleted either way, so it is used once.
function Read-SetupResume([string]$File = $script:SetupResumeFile, [int]$MaxHours = 24) {
    if (-not (Test-Path -LiteralPath $File)) { return $null }
    try { $note = Get-Content -LiteralPath $File -Raw | ConvertFrom-Json }
    catch { $note = $null }
    Remove-Item -LiteralPath $File -Force -ErrorAction SilentlyContinue
    if (-not $note -or -not $note.ProfilePath) { return $null }
    if (((Get-Date) - [datetime]$note.Saved).TotalHours -gt $MaxHours) { return $null }
    return [string]$note.ProfilePath
}

function Clear-SetupResume([string]$File = $script:SetupResumeFile) {
    Remove-Item -LiteralPath $File -Force -ErrorAction SilentlyContinue
}

# Installer exit codes: 0 is done, 1641 and 3010 are done but need a restart, anything else failed.
function Get-ExitResult([int]$Code) {
    if ($Code -eq 0) { return New-StepResult $true 'Done' }
    if ($Code -in 1641, 3010) { return New-StepResult $true 'Done, restart needed' $true }
    if ($Code -eq 1618) { return New-StepResult $false 'Another installation is running (exit code 1618)' }
    return New-StepResult $false "Exit code $Code"
}

# Starts the Windows Time service if needed and resyncs the clock. Returns w32tm's exit code.
function Sync-WindowsTime {
    $svc = Get-Service -Name W32Time -ErrorAction Stop
    if ($svc.StartType -eq 'Disabled') { Set-Service -Name W32Time -StartupType Manual -ErrorAction Stop }
    if ($svc.Status -ne 'Running') { Start-Service -Name W32Time -ErrorAction Stop }
    return Invoke-Program 'w32tm.exe' '/resync /force'
}

# Downloads the latest LogMeIn installer and installs it for a sponsor's DeployID. Returns the exit codes .Curl and
# .Msi ($null when the download failed). $State.Installing is set once the download is done.
function Install-LogMeIn([string]$DeployId, $State = @{}) {
    $msi = Join-Path $env:TEMP 'LogMeIn.msi'
    try {
        $codes = @{ Curl = Invoke-Program 'curl.exe' ('-sS --fail -L https://secure.logmein.com/logmein.msi -o "{0}"' -f $msi); Msi = $null }
        if ($codes.Curl -ne 0) { return $codes }
        $State.Installing = $true
        $codes.Msi = Invoke-Program 'msiexec.exe' ('/i "{0}" /quiet DEPLOYID={1} INSTALLMETHOD=5 FQDNDESC=1' -f $msi, $DeployId)
        return $codes
    } finally {
        Remove-Item -LiteralPath $msi -Force -ErrorAction SilentlyContinue
    }
}

# Windows takes a minute or two to register the device after the package installs. $true once it has.
function Wait-ResolveMdmEnrolled([int]$Minutes) {
    $deadline = (Get-Date).AddMinutes($Minutes)
    while (-not (Test-ResolveMdmEnrolled) -and (Get-Date) -lt $deadline) { Start-Sleep -Seconds 5 }
    return Test-ResolveMdmEnrolled
}

# An installer folder (one holding setup.exe) with this name, anywhere on the given drives or folders.
function Find-InstallerFolder([string]$Name, [string[]]$Roots) {
    foreach ($root in @($Roots | Where-Object { $_ })) {
        $hit = Get-ChildItem -LiteralPath $root -Directory -Recurse -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -eq $Name -and (Test-Path -LiteralPath (Join-Path $_.FullName 'setup.exe')) } |
            Select-Object -First 1
        if ($hit) { return $hit.FullName }
    }
    return $null
}

# Does one step. $Context: Sponsors (name -> DeployID), SilentArgs, InstallerRoots. Throws on errors it can't explain.
function Invoke-SetupStep($Step, [hashtable]$Context) {
    switch ($Step.Kind) {
        'Photographer' {
            $saveError = Set-PhotographerPassword $Step.Target
            if ($saveError) { return New-StepResult $true "Set, but the Computer page can't show it: $saveError" }
            return New-StepResult $true 'Done'
        }
        'TimeZone' {
            Set-TimeZone -Id $Step.Target -ErrorAction Stop
            return New-StepResult $true 'Done'
        }
        'SyncTime' {
            $code = Sync-WindowsTime
            if ($code -eq 0) { return New-StepResult $true 'Done' }
            return New-StepResult $false "w32tm exit code $code; check the network connection"
        }
        'ComputerName' {
            Rename-Computer -NewName $Step.Target -Force -ErrorAction Stop
            return New-StepResult $true 'Renamed, restart needed' $true
        }
        'Restart' {
            return New-StepResult $true 'Restarting' $false $true
        }
        'LogMeIn' {
            $codes = Install-LogMeIn $Context.Sponsors[$Step.Target]
            if ($codes.Curl -ne 0) { return New-StepResult $false "Download failed (curl exit code $($codes.Curl))" }
            return Get-ExitResult $codes.Msi
        }
        'ResolveMdm' {
            $ppkg = Find-ScriptsFile $script:MdmPackage
            if (-not $ppkg) { return New-StepResult $false 'Provisioning.ppkg not found in the Scripts folder' }
            Install-ProvisioningPackage -PackagePath $ppkg -QuietInstall -ErrorAction Stop | Out-Null
            if (Wait-ResolveMdmEnrolled $script:MdmWaitMinutes) { return New-StepResult $true 'Done' }
            return New-StepResult $false "Not enrolled yet after $script:MdmWaitMinutes minutes; check again later"
        }
        'Capture' {
            $folder = Find-InstallerFolder $Step.Target $Context.InstallerRoots
            if (-not $folder) { return New-StepResult $false 'Installer folder not found on the USB drive' }
            return Get-ExitResult (Invoke-Program (Join-Path $folder 'setup.exe') $Context.SilentArgs $folder 'Normal')
        }
        'User' {
            New-SiteUser $Step.Data.Username $Step.Data.FullName $script:DefaultUserPassword
            return New-StepResult $true 'Created with the temporary password'
        }
        'Script' {
            $def = $script:HelperScripts | Where-Object { $_.Name -eq $Step.Data } | Select-Object -First 1
            $state = Get-HelperTaskState $def.Task
            if ($Step.Target -eq 'Off') {
                if ($state -eq 'On') { Set-HelperTaskEnabled $def.Task $false }
                return New-StepResult $true 'Done'
            }
            if ($state -eq 'Not installed') {
                $bat = Find-ScriptsFile $def.Installer
                if (-not $bat) { return New-StepResult $false 'Not found in the Scripts folder' }
                $code = Invoke-Program $bat $null (Split-Path -Parent $bat) 'Normal'
                $state = Get-HelperTaskState $def.Task
                if ($state -eq 'Not installed') { return New-StepResult $false "Installer exit code $code" }
            }
            if ($state -eq 'Off') { Set-HelperTaskEnabled $def.Task $true }
            return New-StepResult $true 'Done'
        }
    }
    return New-StepResult $false "Unknown step '$($Step.Kind)'"
}

# $true once every Capture step in the run has succeeded and nothing needs a restart, so Capture can be opened.
function Test-CaptureReady($State, [object[]]$Steps) {
    if ($State.Restart) { return $false }
    $found = $false
    for ($i = 0; $i -lt $Steps.Count; $i++) {
        if ($Steps[$i].Kind -ne 'Capture') { continue }
        if (-not $State.Results[$i] -or -not $State.Results[$i].Ok) { return $false }
        $found = $true
    }
    return $found
}

# Runs the steps in order and stops at the first that fails. $State.Current is the step running; $State.Results
# holds each finished step's result; $State.Restart is set when any step needs a restart, $State.Reboot when one restarts now.
function Invoke-SetupSteps($State, [object[]]$Steps, [hashtable]$Context) {
    for ($i = 0; $i -lt $Steps.Count; $i++) {
        $State.Current = $i
        try { $r = Invoke-SetupStep $Steps[$i] $Context }
        catch { $r = New-StepResult $false $_.Exception.Message }
        # Restart before the result: the window reads both while the run goes on (Test-CaptureReady).
        if ($r.Restart) { $State.Restart = $true }
        $State.Results[$i] = $r
        if ($r.Reboot) { $State.Reboot = $true; break }
        if (-not $r.Ok) { break }
    }
    $State.Current = -1
}
