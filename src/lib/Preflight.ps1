# Pre-flight check run at launch: what this computer or the toolkit is missing before a setup starts.
# Shell.ps1 shows the result in the header. Requires Status.ps1 (Find-ScriptsFile) and Usb.ps1.

$script:PreflightMinFreeGB = 20

# True when Windows is waiting for a restart: servicing, Windows Update, or a computer rename.
function Test-RestartPending {
    $cv = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion'
    if (Test-Path -LiteralPath "$cv\Component Based Servicing\RebootPending") { return $true }
    if (Test-Path -LiteralPath "$cv\WindowsUpdate\Auto Update\RebootRequired") { return $true }
    $names = 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName'
    $active  = (Get-ItemProperty -LiteralPath "$names\ActiveComputerName" -ErrorAction SilentlyContinue).ComputerName
    $pending = (Get-ItemProperty -LiteralPath "$names\ComputerName" -ErrorAction SilentlyContinue).ComputerName
    return [bool]($active -and $pending -and $active -ne $pending)
}

# Windows' own internet probe (the same one behind the taskbar's "No internet" icon).
function Test-InternetConnected {
    return [bool](Get-NetConnectionProfile -ErrorAction SilentlyContinue |
        Where-Object { "$($_.IPv4Connectivity)" -eq 'Internet' -or "$($_.IPv6Connectivity)" -eq 'Internet' })
}

function Get-SystemDriveFreeGB {
    $disk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'" -ErrorAction SilentlyContinue
    if (-not $disk) { return $null }
    return [math]::Round($disk.FreeSpace / 1GB, 1)
}

# Everything Get-PreflightIssues needs. Slow parts (network, disks), so it runs on a background task.
function Get-PreflightFacts([int]$SponsorCount) {
    $scripts = @($script:HelperScripts | Where-Object { Find-ScriptsFile $_.Installer })
    $mdm = [bool](Find-ScriptsFile $script:MdmPackage)
    return @{
        ScriptsFolder  = ($scripts.Count -gt 0 -or $mdm)
        MdmPackage     = $mdm
        SponsorCount   = $SponsorCount
        Internet       = Test-InternetConnected
        UsbDrives      = @(Get-UsbDriveRoots).Count
        CaptureCount   = @(Get-CaptureInstalls).Count
        FreeGB         = Get-SystemDriveFreeGB
        RestartPending = Test-RestartPending
    }
}

# What is missing, in setup order, each with the page that fixes it ('' when no page does).
function Get-PreflightIssues([hashtable]$Facts) {
    $issues = New-Object System.Collections.Generic.List[object]
    function Add-Issue([string]$Text, [string]$Page) { $issues.Add([pscustomobject]@{ Text = $Text; Page = $Page }) }

    if ($Facts.RestartPending) { Add-Issue 'A restart is pending' 'Computer' }
    if (-not $Facts.Internet) { Add-Issue 'No internet connection' '' }
    if ($null -ne $Facts.FreeGB -and $Facts.FreeGB -lt $script:PreflightMinFreeGB) {
        Add-Issue ('Only {0} GB free on {1}' -f $Facts.FreeGB, $env:SystemDrive) ''
    }
    if ($Facts.SponsorCount -eq 0) { Add-Issue 'No sponsor list for LogMeIn (sponsors.csv)' 'Remote Access' }
    if (-not $Facts.ScriptsFolder) { Add-Issue 'Scripts folder not found next to the toolkit' 'Scripts' }
    elseif (-not $Facts.MdmPackage) { Add-Issue 'Provisioning.ppkg missing from the Scripts folder' 'Remote Access' }
    if ($Facts.UsbDrives -eq 0 -and $Facts.CaptureCount -eq 0) { Add-Issue 'No USB drive for the Capture installers' 'Capture' }
    return $issues.ToArray()
}
