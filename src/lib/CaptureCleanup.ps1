# Capture database cleanup (ported from the Cleanup Tool in SetupTool.ps1).

$script:CaptureDataRoot = 'C:\ProgramData\ExampleImaging'
$script:CaptureProgramRoot = 'C:\Program Files (x86)\Example Imaging Inc'
$script:ScannerCalVersions = @('v3.4.0', 'v3.4.1', 'v3.5.0', 'v3.5.1')

# Installed versions (folders 'Capture v*' under ProgramData\ExampleImaging). A version is dirty when
# any protocol database folder with a one-character name (the site/PID folders) exists.
function Get-CaptureVersions {
    if (-not (Test-Path -LiteralPath $script:CaptureDataRoot)) { return @() }
    return @(Get-ChildItem -LiteralPath $script:CaptureDataRoot -Directory -Filter 'Capture v*' -ErrorAction SilentlyContinue |
        Sort-Object Name | ForEach-Object {
            [pscustomobject]@{
                Name    = $_.Name
                Display = $_.Name
                Path    = $_.FullName
                Dirty   = [bool](Test-Path -Path (Join-Path $_.FullName 'Databases\*\?\'))
            }
        })
}

# Files the cleanup must never delete, wherever they sit under Databases.
$script:CaptureProtectedFiles = @('Registered_Users.sdf')

# Deletes everything under $Dir except protected files. A folder is removed whole only when nothing
# protected lives anywhere inside it; otherwise it is emptied around the protected files.
# Filters by name in the pipeline: Windows PowerShell 5.1 ignores -Exclude when used with -LiteralPath.
function Remove-CaptureDataExceptProtected([string]$Dir) {
    foreach ($item in @(Get-ChildItem -LiteralPath $Dir -Force)) {
        if ($item.PSIsContainer) {
            $hasProtected = @(Get-ChildItem -LiteralPath $item.FullName -Recurse -File -Force |
                Where-Object { $script:CaptureProtectedFiles -contains $_.Name }).Count -gt 0
            if ($hasProtected) { Remove-CaptureDataExceptProtected $item.FullName }
            else { Remove-Item -LiteralPath $item.FullName -Recurse -Force }
        } elseif ($script:CaptureProtectedFiles -notcontains $item.Name) {
            Remove-Item -LiteralPath $item.FullName -Force
        }
    }
}

# Deletes a version's site data. Registered_Users.sdf is always kept.
function Clear-CaptureDatabase([string]$VersionName) {
    $root = Join-Path $script:CaptureDataRoot $VersionName
    Get-ChildItem -Path (Join-Path $root 'SSCT_System_Data*.sdf') -ErrorAction SilentlyContinue |
        Remove-Item -Recurse -Force
    if (Test-Path -LiteralPath (Join-Path $root 'Temp')) {
        Remove-Item -LiteralPath (Join-Path $root 'Temp') -Recurse -Force
    }
    if (Test-Path -LiteralPath (Join-Path $root 'Databases')) {
        Remove-CaptureDataExceptProtected (Join-Path $root 'Databases')
    }
    if (Test-Path -Path 'C:\Calibration Report\*.*') {
        Remove-Item -Path 'C:\Calibration Report\*.*' -Recurse -Force
    }
    $scannerCal = 'C:\ProgramData\ExampleImaging\3D Calibration\Scanner Calibration\data\'
    if ((Test-Path -LiteralPath $scannerCal) -and ($script:ScannerCalVersions -contains ($VersionName -replace '^Capture ', ''))) {
        Remove-Item -LiteralPath $scannerCal -Recurse -Force
    }
}

# Marks the version's diagnostic logs as cleaned by prefixing them with 'CU-'.
function Rename-CaptureLogFiles([string]$VersionName) {
    $dir = 'C:\ProgramData\ExampleImaging\DiagLib'
    if (-not (Test-Path -LiteralPath $dir)) { return }
    Get-ChildItem -LiteralPath $dir -Filter "$VersionName*.log" -ErrorAction SilentlyContinue |
        ForEach-Object { Rename-Item -LiteralPath $_.FullName -NewName "CU-$($_.Name)" -ErrorAction SilentlyContinue }
}

# Forces every member of the local SSCT group to change their password at next logon.
function Set-SsctPasswordExpired {
    foreach ($member in @(Get-LocalGroupMember -Group 'SSCT' -ErrorAction Stop)) {
        $usr = [ADSI]('WinNT://' + ($member.Name -replace '\\', '/'))
        $usr.PasswordExpired = 1
        $usr.SetInfo()
    }
}

# Installed Capture programs (version folders under Program Files that contain the exe).
function Get-CaptureInstalls {
    if (-not (Test-Path -LiteralPath $script:CaptureProgramRoot)) { return @() }
    return @(Get-ChildItem -LiteralPath $script:CaptureProgramRoot -Directory -Filter 'Capture v*' -ErrorAction SilentlyContinue |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'Capture.exe') } |
        Sort-Object Name | ForEach-Object {
            [pscustomobject]@{
                Name    = $_.Name
                Display = $_.Name
                Exe     = Join-Path $_.FullName 'Capture.exe'
            }
        })
}

# Capture entries in Programs and Features. Name is 'Capture v6.1.0'; Source is the folder
# the installer ran from (e.g. 'D:\Example Study (v6.1.0) Part 1\'), which tells apart study builds of the
# same version. Source is empty when the installer did not record one.
function Get-CaptureUninstallEntries {
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    return @(Get-ItemProperty -Path $keys -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -like 'Capture v*' } | ForEach-Object {
            [pscustomobject]@{ Name = $_.DisplayName; Source = [string]$_.InstallSource }
        })
}

# Version ('v3.6.0') of a Capture installer folder: from the folder name, else its path,
# else setup.exe's product version. $null when none is found.
function Get-InstallerVersion([string]$Folder) {
    foreach ($text in @((Split-Path -Leaf $Folder), $Folder)) {
        if ($text -match 'v?(\d+\.\d+\.\d+)') { return 'v' + $Matches[1] }
    }
    $pv = (Get-Item -LiteralPath (Join-Path $Folder 'setup.exe') -ErrorAction SilentlyContinue).VersionInfo.ProductVersion
    if ($pv -match '(\d+\.\d+\.\d+)') { return 'v' + $Matches[1] }
    return $null
}

# Copies Registered_Users.sdf from the first listed version that has one to the versions that have none,
# so every version knows the site's users. An existing Registered_Users.sdf is never overwritten.
# Returns the names of the versions it copied to.
function Copy-RegisteredUsers([string[]]$VersionNames) {
    $files  = @($VersionNames | ForEach-Object { Join-Path $script:CaptureDataRoot "$_\Databases\Registered_Users.sdf" })
    $source = $files | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (-not $source) { return @() }
    $copied = @()
    for ($i = 0; $i -lt $files.Count; $i++) {
        if (Test-Path -LiteralPath $files[$i]) { continue }
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $files[$i]) | Out-Null
        Copy-Item -LiteralPath $source -Destination $files[$i] -ErrorAction Stop
        $copied += $VersionNames[$i]
    }
    return $copied
}
