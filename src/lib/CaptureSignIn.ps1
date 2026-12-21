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
# in the password box. Sets $State.Outcome to 'Filled', or 'Timeout' when the sign-in page never showed.
function Invoke-CaptureSignIn([string]$Exe, [string]$Login, $State, [int]$TimeoutSeconds = 90) {
    Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
    if (-not (Get-CaptureProcess $Exe)) {
        Start-Process -FilePath $Exe -WorkingDirectory (Split-Path -Parent $Exe) | Out-Null
    }
    $State.Outcome = 'Timeout'
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 500
        $proc = Get-CaptureProcess $Exe
        if (-not $proc -or $proc.MainWindowHandle -eq [IntPtr]::Zero) { continue }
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
