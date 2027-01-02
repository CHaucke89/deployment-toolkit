# Read-only machine checks for the pages and the pre-flight check, plus the helper scripts and the Resolve MDM
# package. Requires CaptureCleanup.ps1 (Capture paths).

function Get-MachineInfo {
    $product = Get-CimInstance Win32_ComputerSystemProduct -ErrorAction SilentlyContinue
    $bios    = Get-CimInstance Win32_BIOS -ErrorAction SilentlyContinue
    # Lenovo keeps the readable model name in Version; other vendors use Name.
    $model = if ($product.Vendor -like 'Lenovo*') { $product.Version } else { $product.Name }
    return [pscustomobject]@{ ServiceTag = $bios.SerialNumber; Model = $model }
}

function Get-WifiStatus {
    $conn = Get-NetAdapter -Physical -ErrorAction SilentlyContinue |
        Where-Object { $_.PhysicalMediaType -eq 'Native 802.11' -and $_.Status -eq 'Up' } |
        Get-NetConnectionProfile -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($conn) { return "Connected ($($conn.Name))" }
    return 'Not connected'
}

function Get-BitLockerSummary {
    try { $vol = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction Stop }
    catch { return 'Unknown' }
    $hasRecovery = @($vol.KeyProtector | Where-Object { "$($_.KeyProtectorType)" -eq 'RecoveryPassword' }).Count -gt 0
    switch ("$($vol.VolumeStatus)") {
        'FullyEncrypted' {
            if ("$($vol.ProtectionStatus)" -ne 'On') { return 'Encrypted, protection off' }
            if (-not $hasRecovery) { return 'Encrypted, no recovery key' }
            return 'Encrypted'
        }
        'EncryptionInProgress' { return "Encrypting ($($vol.EncryptionPercentage)%)" }
        'DecryptionInProgress' { return "Decrypting ($($vol.EncryptionPercentage)%)" }
        default                { return 'Not encrypted' }
    }
}

# Good when fully protected, Warn while encrypting/decrypting or when encrypted with a gap, Bad otherwise.
function Get-BitLockerState([string]$Summary) {
    if ($Summary -eq 'Encrypted') { return 'Good' }
    if ($Summary -match '^(Encrypt|Decrypt)') { return 'Warn' }
    return 'Bad'
}

# Programs and Features entries: Name (DisplayName) and Source (InstallSource). Reads only those two values,
# several times faster than Get-ItemProperty, which reads every value of every key.
function Get-UninstallEntries {
    foreach ($root in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
                      'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall') {
        foreach ($key in @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
            [pscustomobject]@{ Name = [string]$key.GetValue('DisplayName'); Source = [string]$key.GetValue('InstallSource') }
        }
    }
}

function Test-LogMeInInstalled {
    return [bool](Get-UninstallEntries | Where-Object { $_.Name -eq 'LogMeIn' })
}

# Resolve MDM (Miradore) enrollment, read from the Windows MDM enrollment keys.
function Test-ResolveMdmEnrolled {
    foreach ($key in @(Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Enrollments' -ErrorAction SilentlyContinue)) {
        $p = Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction SilentlyContinue
        if ($p.ProviderID -eq 'MiradoreMDM' -or $p.DiscoveryServiceFullURL -like 'https://gateway.miradore.com/*' -or
            $p.UPN -like '*@mdm.gotoresolve.com') { return $true }
    }
    return $false
}

# Site ID that Capture last logged for a protocol (newest log first). Empty when none is logged;
# the Cleanup Tool renames a cleaned version's logs, so a cleaned version shows no Site ID until it is set again.
function Get-SiteIdFromLogs([string]$VersionName, [string]$Protocol) {
    $pattern = "Center ID set to (\S+) for '{0}'" -f [regex]::Escape($Protocol)
    $logs = Get-ChildItem -LiteralPath (Join-Path $script:CaptureDataRoot 'DiagLib') -Filter "$VersionName*.log" -ErrorAction SilentlyContinue
    foreach ($log in @($logs | Sort-Object LastWriteTime -Descending)) {
        $hit = Select-String -LiteralPath $log.FullName -Pattern $pattern -ErrorAction SilentlyContinue | Select-Object -Last 1
        if ($hit) { return $hit.Matches[0].Groups[1].Value }
    }
    return ''
}

# Installed protocols (Studies) per Capture version. SSO = the version has study_web_configs.sdf.
function Get-CaptureProtocols([switch]$WithSiteId) {
    return @(foreach ($v in (Get-CaptureVersions)) {
        $sso = Test-Path -LiteralPath (Join-Path $v.Path 'study_web_configs.sdf')
        foreach ($study in @(Get-ChildItem -LiteralPath (Join-Path $v.Path 'Studies') -ErrorAction SilentlyContinue)) {
            $siteId = if ($WithSiteId) { Get-SiteIdFromLogs $v.Name $study.Name } else { '' }
            [pscustomobject]@{ Protocol = $study.Name; Version = $v.Display; SiteID = $siteId; SSO = $sso }
        }
    })
}

# True when protocols are installed and every one is on an SSO version, so local site users are usually not needed.
function Test-SsoOnly([object[]]$Protocols) {
    $Protocols = @($Protocols | Where-Object { $_ })
    return ($Protocols.Count -gt 0 -and @($Protocols | Where-Object { -not $_.SSO }).Count -eq 0)
}

# Summary status for the site users row: no SSCT users is expected when only SSO protocols are installed.
function Get-SiteUsersState([int]$UserCount, [object[]]$Protocols) {
    if ($UserCount -gt 0 -or (Test-SsoOnly $Protocols)) { return 'Good' }
    return 'Warn'
}

# Initials and date for a signed-off note, as in 'AB 29DEC2026' (English month names whatever Windows' language).
function Get-SignOff([string]$Initials, [datetime]$Date) {
    $day = $Date.ToString('ddMMMyyyy', [System.Globalization.CultureInfo]::InvariantCulture).ToUpperInvariant()
    return "$($Initials.Trim()) $day".Trim()
}

# Puts the signed 'No user sheet provided.' note above the comments, where the report's picture shows it, replacing an earlier one.
function Add-NoSheetNote([string]$Comments, [string]$Initials, [datetime]$Date) {
    $rest = ($Comments -creplace 'No user sheet provided\.[^\r\n]*? \d{2}[A-Z]{3}\d{4}').Trim()
    return "No user sheet provided. $(Get-SignOff $Initials $Date)`r`n$rest".Trim()
}

# helper scripts: scheduled task name and installer path (relative to the Scripts folder).
$script:HelperScripts = @(
    [pscustomobject]@{ Name = 'Reboot script';         Task = 'RebootShutdown'; Installer = 'Reboot Script\wtrbt.bat' }
    [pscustomobject]@{ Name = 'BGInfo';                Task = 'BginfoDesktop';  Installer = 'bginfo\bginfosetup.bat' }
    [pscustomobject]@{ Name = 'Windows Update script'; Task = 'WindowsUpdate';  Installer = 'WindowsUpdate\WindowsUpdate\WindowsUpdate.bat' }
)
$script:MdmPackage = 'ResolveMDM\Provisioning.ppkg'

# Looks in a Scripts folder next to the script/exe first, then the old Setup Tool location.
function Find-ScriptsFile([string]$RelPath) {
    foreach ($root in @((Join-Path $scriptDir 'Scripts'), 'C:\tools\Setup_Tool\Scripts')) {
        $path = Join-Path $root $RelPath
        if (Test-Path -LiteralPath $path) { return $path }
    }
    return $null
}

# Task name -> 'Not installed', 'On' or 'Off', from one Get-ScheduledTask call (each takes about half a second).
function Get-HelperTaskStates([string[]]$Tasks) {
    $states = @{}
    foreach ($n in $Tasks) { $states[$n] = 'Not installed' }
    foreach ($t in @(Get-ScheduledTask -TaskName $Tasks -ErrorAction SilentlyContinue)) {
        if ($states[$t.TaskName] -eq 'Not installed') { $states[$t.TaskName] = if ("$($t.State)" -eq 'Disabled') { 'Off' } else { 'On' } }
    }
    return $states
}

function Get-HelperTaskState([string]$Task) { return (Get-HelperTaskStates $Task)[$Task] }

function Set-HelperTaskEnabled([string]$Task, [bool]$Enabled) {
    $t = Get-ScheduledTask -TaskName $Task -ErrorAction Stop | Select-Object -First 1
    if ($Enabled) { $t | Enable-ScheduledTask -ErrorAction Stop | Out-Null }
    else          { $t | Disable-ScheduledTask -ErrorAction Stop | Out-Null }
}

# Page that fixes each Summary check, for the sidebar dots and opening a Summary row.
$script:CheckPages = @{
    'Computer name'    = 'Computer'
    'Date and time'    = 'Computer'
    'Time zone'        = 'Computer'
    'BitLocker'        = 'Remote Access'
    'LogMeIn'          = 'Remote Access'
    'Resolve MDM'      = 'Remote Access'
    'Capture' = 'Capture'
    'Site users'       = 'Users'
}
$script:SiteIdPage = 'Cleanup Tool'

# Worst state per page ('Bad' over 'Warn' over 'Good') from the Summary's check states; a protocol without
# a Site ID or a version that needs cleanup makes the Cleanup Tool 'Warn'. Pages with no checks are left out.
function Get-PageStates([hashtable]$CheckStates, [object[]]$Protocols, [int]$DirtyCount) {
    $rank = @{ Good = 1; Warn = 2; Bad = 3 }
    $pages = @{}
    $add = {
        param($Page, $State)
        if (-not $Page -or -not $rank.ContainsKey([string]$State)) { return }
        if (-not $pages.ContainsKey($Page) -or $rank[$State] -gt $rank[$pages[$Page]]) { $pages[$Page] = $State }
    }
    foreach ($k in $CheckStates.Keys) { & $add $script:CheckPages[$k] $CheckStates[$k] }
    foreach ($p in @($Protocols | Where-Object { $_ })) {
        & $add $script:SiteIdPage $(if ($p.SiteID) { 'Good' } else { 'Warn' })
    }
    if ($DirtyCount) { & $add $script:SiteIdPage 'Warn' }
    return $pages
}
