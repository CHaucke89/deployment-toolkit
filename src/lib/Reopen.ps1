# Reopens the toolkit on a given page after a restart. Run/RunOnce can't start an elevated program, so a one-shot
# scheduled task runs it at the next sign-in instead, and every start removes that task again.

$script:ReopenTask = 'DeployToolkit Reopen'

function Register-ReopenTask([string]$Page) {
    $toolkitArgs = '-CsvPath "{0}" -SilentArgs "{1}" -StartPage "{2}"' -f $CsvPath, $SilentArgs, $Page
    if ($isExe) {
        $action = New-ScheduledTaskAction -Execute $procPath -Argument $toolkitArgs -WorkingDirectory $scriptDir
    } else {
        $action = New-ScheduledTaskAction -Execute 'powershell.exe' -WorkingDirectory $scriptDir -Argument (
            '-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}" {1}' -f $scriptPath, $toolkitArgs)
    }
    # The SID still matches after a rename; DOMAIN\user would not for a local account.
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $trigger   = New-ScheduledTaskTrigger -AtLogOn -User $sid
    $principal = New-ScheduledTaskPrincipal -UserId $sid -LogonType Interactive -RunLevel Highest
    $settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)
    Register-ScheduledTask -TaskName $script:ReopenTask -Action $action -Trigger $trigger -Principal $principal `
        -Settings $settings -Force -ErrorAction Stop | Out-Null
    Write-Log "Registered the '$script:ReopenTask' task to reopen the toolkit on the $Page page at the next sign-in"
}

function Remove-ReopenTask {
    try {
        $svc = New-Object -ComObject Schedule.Service
        $svc.Connect()
        $folder = $svc.GetFolder('\')
        $null = $folder.GetTask($script:ReopenTask)
    } catch { return }   # not registered
    try {
        $folder.DeleteTask($script:ReopenTask, 0)
        Write-Log "Removed the '$script:ReopenTask' task"
    } catch { Write-Log "Could not remove the '$script:ReopenTask' task: $($_.Exception.Message)" 'WARN' }
}

Remove-ReopenTask
