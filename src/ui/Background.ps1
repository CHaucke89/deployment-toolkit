# Background tasks: the work runs on its own runspace so the window stays responsive, and one timer on the UI
# thread reports progress and finishes each task. A runspace can't see toolkit functions or $script: variables, so
# pass the ones the work uses with -Functions and -Variables. Write-Log and control updates belong in OnTick/OnDone, which run on the UI thread.

$script:BackgroundTasks = New-Object System.Collections.ArrayList

# Runs inside the task's runspace: recreates the work there (a script block runs in the runspace it was made in)
# and keeps the message of anything it throws.
$script:BackgroundRunner = {
    param([string]$Work, $State, $Outcome, [object[]]$Arguments)
    try { & ([scriptblock]::Create($Work)) $State @Arguments }
    catch { $Outcome.Error = $_.Exception.Message }
}

# Starts $Work as param($State, <ArgumentList>) and returns the task. $State is a synchronized hashtable, seeded
# from -State, that the work updates as it goes. Every 250 ms OnTick gets the task; when the work ends OnDone gets
# it with .Result (the work's output), .Error (the message of what it threw, else $null) and .Watch (a stopwatch).
# Closing the window while a task with a -Name runs asks first. Mark tasks that install software with -Installer.
function Start-BackgroundTask {
    param(
        [Parameter(Mandatory)][scriptblock]$Work,
        [scriptblock]$OnDone,
        [scriptblock]$OnTick,
        [object[]]$ArgumentList,
        [hashtable]$State = @{},
        [string[]]$Functions,
        [string[]]$Variables,
        [string]$Name,
        [switch]$Installer
    )
    $iss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault2()
    # A new runspace starts with the machine's execution policy, which can stop cmdlets loading their modules.
    $iss.ExecutionPolicy = 'Bypass'
    foreach ($f in $Functions) {
        $def = (Get-Command $f -CommandType Function).Definition
        $iss.Commands.Add((New-Object System.Management.Automation.Runspaces.SessionStateFunctionEntry($f, $def)))
    }
    foreach ($v in $Variables) {
        $iss.Variables.Add((New-Object System.Management.Automation.Runspaces.SessionStateVariableEntry($v, (Get-Variable $v -Scope Script).Value, '')))
    }
    $ps = [PowerShell]::Create()
    $ps.Runspace = [runspacefactory]::CreateRunspace($iss)
    $ps.Runspace.Open()

    $task = [pscustomobject]@{
        Name = $Name; Installer = [bool]$Installer; State = [hashtable]::Synchronized($State); Outcome = [hashtable]::Synchronized(@{ Error = $null })
        OnTick = $OnTick; OnDone = $OnDone; PowerShell = $ps; Handle = $null
        Watch = [System.Diagnostics.Stopwatch]::StartNew(); Done = $false; Result = $null; Error = $null
    }
    [void]$ps.AddScript($script:BackgroundRunner).AddArgument($Work.ToString())
    [void]$ps.AddArgument($task.State).AddArgument($task.Outcome).AddArgument($ArgumentList)
    $task.Handle = $ps.BeginInvoke()
    [void]$script:BackgroundTasks.Add($task)
    $backgroundTimer.Start()
    return $task
}

# Windows runs one installer at a time (msiexec fails with 1618 otherwise). Call before starting an install:
# returns $false, after saying so, while an -Installer task is still running.
function Test-InstallerFree {
    $busy = @($script:BackgroundTasks | Where-Object { $_.Installer })
    if ($busy.Count -eq 0) { return $true }
    Show-Message "Wait for the $($busy[0].Name) to finish first. Windows runs one installer at a time." 'Warning'
    return $false
}

# Runs a program and waits for it to exit. For background work: pass it in with -Functions 'Invoke-Program'.
function Invoke-Program([string]$File, [string]$Arguments, [string]$WorkDir, [string]$WindowStyle = 'Hidden') {
    $p = @{ FilePath = $File; PassThru = $true; WindowStyle = $WindowStyle; ErrorAction = 'Stop' }
    if ($Arguments) { $p.ArgumentList = $Arguments }
    if ($WorkDir)   { $p.WorkingDirectory = $WorkDir }
    $proc = Start-Process @p
    $null = $proc.Handle   # cache handle so ExitCode is readable after exit
    $proc.WaitForExit()
    return $proc.ExitCode
}

function Invoke-TaskCallback($Task, [scriptblock]$Callback) {
    try { & $Callback $Task }
    catch { Write-Log "Background task '$($Task.Name)': $($_.Exception.Message)" 'ERROR' }
}

$backgroundTimer = New-Object System.Windows.Forms.Timer
$backgroundTimer.Interval = 250
$backgroundTimer.Add_Tick({
    foreach ($task in @($script:BackgroundTasks)) {
        # A message box in a callback keeps this timer ticking, so a nested tick may have finished it already.
        if (-not $script:BackgroundTasks.Contains($task)) { continue }
        if (-not $task.Handle.IsCompleted) {
            if ($task.OnTick) { Invoke-TaskCallback $task $task.OnTick }
            continue
        }
        $script:BackgroundTasks.Remove($task)
        $task.Watch.Stop()
        try { $task.Result = $task.PowerShell.EndInvoke($task.Handle) }
        catch { $task.Outcome.Error = $_.Exception.Message }
        $task.Error = $task.Outcome.Error
        $task.PowerShell.Runspace.Dispose()
        $task.PowerShell.Dispose()
        $task.Done = $true
        if ($task.OnDone) { Invoke-TaskCallback $task $task.OnDone }
    }
    if ($script:BackgroundTasks.Count -eq 0) { $backgroundTimer.Stop() }
})

# Closing the window ends any work still running, so ask first while a named task is busy.
$form.Add_FormClosing({
    param($sender, $e)
    $names = @($script:BackgroundTasks | Where-Object { $_.Name } | ForEach-Object { $_.Name })
    if ($names.Count -eq 0) { return }
    $answer = [System.Windows.Forms.MessageBox]::Show($form,
        "Still running: $($names -join ', ').`nClose the toolkit anyway? This stops it before it finishes.",
        $appTitle, 'YesNo', 'Warning')
    if ($answer -eq [System.Windows.Forms.DialogResult]::Yes) { Write-Log "Closed while running: $($names -join ', ')" 'WARN' }
    else { $e.Cancel = $true }
})
