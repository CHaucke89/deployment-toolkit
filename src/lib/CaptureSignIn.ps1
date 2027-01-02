# Opens Capture and fills the trainer login into its sign-in page with UI Automation.
# Capture opens on a page of buttons; btnSetup leads to the sign-in page (txtUser, pwdPassword).

# The Capture install to open: the one matching $Version ('v6.1.0') if given and installed, else the newest.
function Select-CaptureInstall([object[]]$Installs, [string]$Version) {
    $installs = @($Installs | Where-Object { $_ })
    if ($Version) {
        $match = $installs | Where-Object { $_.Name -like "Capture $Version*" } | Select-Object -First 1
        if ($match) { return $match }
    }
    return $installs | Sort-Object { Get-CaptureVersionNumber $_.Name } | Select-Object -Last 1
}

# [version] from a name like 'Capture v6.1.0', or 0.0 when it has none.
function Get-CaptureVersionNumber([string]$Name) {
    if ($Name -match '(\d+(\.\d+)+)') { return [version]$Matches[1] }
    return [version]'0.0'
}

function Get-CaptureProcess([string]$Exe) {
    return Get-Process -Name 'Capture' -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -eq $Exe } | Select-Object -First 1
}

function Find-AutomationElement($Parent, [string]$AutomationId) {
    $cond = New-Object System.Windows.Automation.PropertyCondition(
        [System.Windows.Automation.AutomationElement]::AutomationIdProperty, $AutomationId)
    return $Parent.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $cond)
}

# Starts Capture unless that version is already open, presses Setup, fills in the user box and puts the cursor
# in the password box. Sets $State.Outcome to 'Filled', 'NotOpened' when Capture could not start, 'Closed' when it was
# closed first, or 'Timeout' when the sign-in page never showed.
function Invoke-CaptureSignIn([string]$Exe, [string]$Login, $State, [int]$TimeoutSeconds = 90) {
    Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
    $State.Outcome = 'NotOpened'
    $proc = Get-CaptureProcess $Exe
    if (-not $proc) {
        try { $proc = Start-Process -FilePath $Exe -WorkingDirectory (Split-Path -Parent $Exe) -PassThru -ErrorAction Stop }
        catch { $State.LastError = $_.Exception.Message; return }
    }
    $State.Outcome = 'Timeout'
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 500
        if ($proc.HasExited) {
            $proc = Get-CaptureProcess $Exe
            if (-not $proc) { $State.Outcome = 'Closed'; return }
        }
        $proc.Refresh()   # MainWindowHandle is cached
        if ($proc.MainWindowHandle -eq [IntPtr]::Zero) { continue }
        # The window changes pages under us, so an element can vanish between finding and using it: try again.
        try {
            $win = [System.Windows.Automation.AutomationElement]::FromHandle($proc.MainWindowHandle)
            $user = Find-AutomationElement $win 'txtUser'
            if ($user) {
                $user.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($Login)
                $password = Find-AutomationElement $win 'pwdPassword'
                if ($password) { $password.SetFocus() }
                $State.Outcome = 'Filled'
                return
            }
            $setup = Find-AutomationElement $win 'btnSetup'
            if ($setup) {
                $setup.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
                Start-Sleep -Seconds 1
            }
        } catch { $State.LastError = $_.Exception.Message }
    }
}

# Invoke-CaptureSignIn as a script for its own powershell.exe, printing the outcome as JSON.
function New-CaptureSignInScript([string]$Exe, [string]$Login) {
    $lines = foreach ($f in 'Get-CaptureProcess', 'Find-AutomationElement', 'Invoke-CaptureSignIn') {
        "function $f {`n$((Get-Command $f -CommandType Function).Definition)`n}"
    }
    $quote = { param($t) "'" + ($t -replace "'", "''") + "'" }
    $lines += '$s = @{{}}; Invoke-CaptureSignIn {0} {1} $s; $s | ConvertTo-Json -Compress' -f (& $quote $Exe), (& $quote $Login)
    return ($lines -join "`n")
}

# Runs the sign-in in a hidden powershell.exe. UI Automation loads WPF, which makes its process DPI aware: in the
# toolkit's own process that rescales every font in the window. Sets $State.Outcome and $State.LastError.
function Invoke-CaptureSignInIsolated([string]$Exe, [string]$Login, $State) {
    $State.Outcome = 'NotOpened'
    $script = New-CaptureSignInScript $Exe $Login
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $psi.Arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand ' +
        [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($script))
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    # Invoke-CaptureSignIn gives up by itself, so this read ends.
    $out = $p.StandardOutput.ReadToEnd()
    $p.WaitForExit()
    $json = @($out -split "`r?`n" | Where-Object { $_.StartsWith('{') })
    if ($json.Count) {
        $result = $json[-1] | ConvertFrom-Json
        $State.Outcome = $result.Outcome
        $State.LastError = $result.LastError
    } else { $State.LastError = "The sign-in helper stopped (exit code $($p.ExitCode))." }
}
