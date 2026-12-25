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
# Windows PowerShell 5.1 ignores -Exclude with -LiteralPath, so protected names are looked up with -Filter instead.
function Remove-CaptureDataExceptProtected([string]$Dir) {
    foreach ($item in @(Get-ChildItem -LiteralPath $Dir -Force)) {
        if ($item.PSIsContainer) {
            $hasProtected = @($script:CaptureProtectedFiles | Where-Object {
                Get-ChildItem -LiteralPath $item.FullName -Recurse -File -Force -Filter $_ | Select-Object -First 1 }).Count -gt 0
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
    $scannerCal = Join-Path $script:CaptureDataRoot '3D Calibration\Scanner Calibration\data\'
    if ((Test-Path -LiteralPath $scannerCal) -and ($script:ScannerCalVersions -contains ($VersionName -replace '^Capture ', ''))) {
        Remove-Item -LiteralPath $scannerCal -Recurse -Force
    }
}

# Marks the version's diagnostic logs as cleaned by prefixing them with 'CU-'.
function Rename-CaptureLogFiles([string]$VersionName) {
    $dir = Join-Path $script:CaptureDataRoot 'DiagLib'
    if (-not (Test-Path -LiteralPath $dir)) { return }
    Get-ChildItem -LiteralPath $dir -Filter "$VersionName*.log" -ErrorAction SilentlyContinue |
        ForEach-Object { Rename-Item -LiteralPath $_.FullName -NewName "CU-$($_.Name)" -ErrorAction SilentlyContinue }
}

function Set-SsctPasswordExpired {
    foreach ($member in @(Get-LocalGroupMember -Group $script:SiteUserGroup -ErrorAction Stop)) {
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

# Capture entries in Programs and Features (Get-UninstallEntries, Status.ps1). Name is 'Capture v6.1.0';
# Source is the folder the installer ran from (e.g. 'D:\Example Study (v6.1.0) Part 1\'), which tells apart study
# builds of the same version. Source is empty when the installer did not record one.
function Get-CaptureUninstallEntries {
    return @(Get-UninstallEntries | Where-Object { $_.Name -like 'Capture v*' })
}

# Folder names the installs were run from, as a site profile's Installers list names them.
function Get-CaptureSourceFolders([object[]]$Entries) {
    return @($Entries | Where-Object { $_.Source } | ForEach-Object { Split-Path -Leaf $_.Source.TrimEnd('\') })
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

# Installer list text for each folder, in order: Label and a dimmed Detail. 'Acme AX-101 (-1234) (2026-08-13) (v6.1.0) Part 1'
# has the label 'Acme-1234 (v6.1.0)': the words before the first one with a digit (the protocol), then the billing code and
# version. Its detail is the folder name, or the path when that name is listed twice. A name without those parts is its
# own label, with the path as detail.
function Get-InstallerLabels([string[]]$Folders) {
    $rows = @(foreach ($folder in $Folders) {
        $name = Split-Path -Leaf $folder
        if (-not $name) { $name = $folder }   # setup.exe in the drive root
        $version = Get-InstallerVersion $folder
        $label = $null
        if ($version -and $name -match '^(?<Sponsor>\S+(\s+[^\s\d]+(?!\S))*).*?\(-(?<Code>\d{4})\)') {
            $label = '{0}-{1} ({2})' -f $Matches.Sponsor, $Matches.Code, $version
        }
        [pscustomobject]@{ Label = $label; Name = $name; Folder = $folder }
    })
    foreach ($row in $rows) {
        $label = if ($row.Label) { $row.Label } else { $row.Name }
        $unique = @($rows | Where-Object { $_.Name -eq $row.Name }).Count -eq 1
        $detail = if ($row.Label -and $unique) { $row.Name } else { $row.Folder }
        [pscustomobject]@{ Label = $label; Detail = $detail }
    }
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
