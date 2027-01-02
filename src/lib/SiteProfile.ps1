# Site profile: a <computer name>.json (or older site-profile.json) with the settings for one computer. Requires Validation.ps1.

$script:SiteProfileName = 'site-profile.json'

# A profile is saved as its computer name, so each laptop's file is unique. site-profile.json when it has no plain name.
function Get-SiteProfileFileName([string]$ComputerName) {
    $name = ([string]$ComputerName).Trim().ToUpper()
    if ($name -and (Test-ComputerName $name)) { return "$name.json" }
    return $script:SiteProfileName
}

# The profile for this computer: <ComputerName>.json, then site-profile.json, the toolkit folder before USB drives.
# Otherwise every <code>X<site>-<laptop>.json found, so the caller can use the only one or ask which.
function Find-SiteProfile([string]$ToolkitDir, [string[]]$UsbRoots, [string]$ComputerName) {
    $dirs = @(@($ToolkitDir) + @($UsbRoots) | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Container) })
    $names = @($script:SiteProfileName)
    if ($ComputerName) { $names = @("$ComputerName.json") + $names }
    foreach ($name in $names) {
        foreach ($dir in $dirs) {
            $path = Join-Path $dir $name
            if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
        }
    }
    $found = foreach ($dir in $dirs) {
        Get-ChildItem -LiteralPath $dir -Filter '*.json' -File -ErrorAction SilentlyContinue |
            Where-Object { Split-StudyComputerName $_.BaseName }
    }
    # One per name: the toolkit folder can be the USB drive itself, or hold copies of its profiles.
    return @($found | Group-Object Name | ForEach-Object { $_.Group[0].FullName })
}

# {Serial} becomes the service tag's letters and digits, shortened from the left so the name fits in 15 characters.
function Expand-ComputerName([string]$Pattern, [string]$Serial) {
    if ($Pattern -notmatch '\{Serial\}') { return $Pattern }
    $tag = $Serial -replace '[^A-Za-z0-9]', ''
    $rest = $Pattern -replace '\{Serial\}', ''
    $room = 15 - $rest.Length
    if ($room -lt 1) { return $rest }
    if ($tag.Length -gt $room) { $tag = $tag.Substring($tag.Length - $room) }
    return ($Pattern -replace '\{Serial\}', $tag)
}

# Study computers are named <study billing code>X<site number>-<laptop number>, e.g. ABC123X045-1 (-2 for a replacement).
function New-StudyComputerName([string]$BillingCode, [string]$SiteNumber, [string]$Laptop = '1') {
    $code = $BillingCode.Trim()
    $site = $SiteNumber.Trim()
    $n = $Laptop.Trim()
    if (-not $n) { $n = '1' }
    if (-not $code -or -not $site) { return '' }
    return ('{0}X{1}-{2}' -f $code, $site, $n).ToUpper()
}

# The billing code, site number and laptop number back out of a study computer name; $null for a name that isn't one.
function Split-StudyComputerName([string]$Name) {
    $m = [regex]::Match($Name, '^(.+)X([^X]+)-(\d+)$', 'IgnoreCase')
    if (-not $m.Success) { return $null }
    return [pscustomobject]@{ BillingCode = $m.Groups[1].Value; SiteNumber = $m.Groups[2].Value; Laptop = $m.Groups[3].Value }
}

# Parses and checks a profile. Returns .Profile (the fields it understood) and .Problems (what it couldn't use).
# Names are checked against what this computer and toolkit offer: time zone Ids, sponsor names and script names.
function ConvertFrom-SiteProfile([string]$Json, [string]$Serial, [string[]]$TimeZoneIds, [string[]]$Sponsors, [string[]]$Scripts) {
    $problems = New-Object System.Collections.Generic.List[string]
    try { $raw = $Json | ConvertFrom-Json -ErrorAction Stop }
    # The parser's own message can quote the file, password included, and problems are logged.
    catch { return [pscustomobject]@{ Profile = $null; Problems = @('Not valid JSON. Check for a missing comma, quote or bracket.') } }
    if ($raw -isnot [System.Management.Automation.PSCustomObject]) { return [pscustomobject]@{ Profile = $null; Problems = @('Expected { ... } at the top of the file') } }

    $known = 'Site', 'ComputerName', 'PhotographerPassword', 'TimeZone', 'Sponsor', 'Installers', 'Users', 'Scripts', 'ResolveMdm'
    foreach ($name in $raw.PSObject.Properties.Name) {
        if ($known -notcontains $name) { $problems.Add("Unknown field '$name' ignored") }
    }

    $p = [ordered]@{ Site = [string]$raw.Site; ComputerName = ''; PhotographerPassword = ''; TimeZone = ''; Sponsor = ''
                     Installers = @(); Users = @(); Scripts = [ordered]@{}; ResolveMdm = [bool]$raw.ResolveMdm }

    if ($raw.ComputerName) {
        $name = Expand-ComputerName ([string]$raw.ComputerName) $Serial
        if (Test-ComputerName $name) { $p.ComputerName = $name }
        else { $problems.Add("Computer name '$name' is not valid (1-15 letters, digits or hyphens)") }
    }
    if ($raw.PhotographerPassword) {
        $p.PhotographerPassword = ConvertTo-PhotographerPassword ([string]$raw.PhotographerPassword)
        if (-not $p.PhotographerPassword) { $problems.Add('Site Photographer password needs at least one letter') }
    }
    if ($raw.TimeZone) {
        if ($TimeZoneIds -contains $raw.TimeZone) { $p.TimeZone = [string]$raw.TimeZone }
        else { $problems.Add("Unknown time zone '$($raw.TimeZone)'") }
    }
    if ($raw.Sponsor) {
        $match = @($Sponsors | Where-Object { $_ -eq $raw.Sponsor })
        if ($match.Count) { $p.Sponsor = $match[0] }
        else { $problems.Add("Sponsor '$($raw.Sponsor)' is not in the sponsor list") }
    }
    $p.Installers = @($raw.Installers | Where-Object { $_ } | ForEach-Object { [string]$_ })
    foreach ($u in @($raw.Users | Where-Object { $_ })) {
        $username = ConvertTo-SiteUsername $u.First $u.Last
        if (-not $username) { $problems.Add("User '$($u.First) $($u.Last)' needs a first and last name"); continue }
        $p.Users += [pscustomobject]@{ Username = $username; FullName = Join-FullName $u.Prefix $u.First $u.Last }
    }
    if ($raw.Scripts) {
        foreach ($s in $raw.Scripts.PSObject.Properties) {
            if ($Scripts -contains $s.Name) { $p.Scripts[$s.Name] = [bool]$s.Value }
            else { $problems.Add("Unknown script '$($s.Name)'") }
        }
    }
    return [pscustomobject]@{ Profile = [pscustomobject]$p; Problems = $problems.ToArray() }
}

# A profile's fields as written, for the profile editor: ComputerName keeps {Serial} and users keep Prefix/First/Last.
# Scripts maps a script name to $true/$false; a script left out is not touched. $null when the text is not a JSON object.
function Get-SiteProfileFields([string]$Json) {
    try { $raw = $Json | ConvertFrom-Json -ErrorAction Stop } catch { return $null }
    if ($raw -isnot [System.Management.Automation.PSCustomObject]) { return $null }
    $scripts = [ordered]@{}
    if ($raw.Scripts) { foreach ($s in $raw.Scripts.PSObject.Properties) { $scripts[$s.Name] = [bool]$s.Value } }
    return [pscustomobject]@{
        Site = [string]$raw.Site; ComputerName = [string]$raw.ComputerName; PhotographerPassword = [string]$raw.PhotographerPassword
        TimeZone = [string]$raw.TimeZone; Sponsor = [string]$raw.Sponsor; ResolveMdm = [bool]$raw.ResolveMdm; Scripts = $scripts
        Installers = @($raw.Installers | Where-Object { $_ } | ForEach-Object { [string]$_ })
        Users = @($raw.Users | Where-Object { $_ } | ForEach-Object {
            [pscustomobject]@{ Prefix = [string]$_.Prefix; First = [string]$_.First; Last = [string]$_.Last } })
    }
}

# Get-SiteProfileFields for a file; $null when it can't be read or isn't a profile.
function Read-SiteProfileFields([string]$Path) {
    try { return Get-SiteProfileFields ([System.IO.File]::ReadAllText($Path)) } catch { return $null }
}

# The profile editor's fields as profile JSON text, leaving out empty ones.
function ConvertTo-SiteProfileJson($Fields) {
    $out = [ordered]@{}
    foreach ($name in 'Site', 'ComputerName', 'PhotographerPassword', 'TimeZone', 'Sponsor') {
        $value = ([string]$Fields.$name).Trim()
        if ($value) { $out[$name] = $value }
    }
    $installers = @($Fields.Installers | Where-Object { $_ })
    if ($installers.Count) { $out.Installers = $installers }
    $users = @($Fields.Users | Where-Object { $_.First -or $_.Last } | ForEach-Object {
        $u = [ordered]@{}
        if ($_.Prefix) { $u.Prefix = $_.Prefix.Trim() }
        $u.First = ([string]$_.First).Trim()
        $u.Last = ([string]$_.Last).Trim()
        $u
    })
    if ($users.Count) { $out.Users = $users }
    if ($Fields.Scripts -and $Fields.Scripts.Count) { $out.Scripts = $Fields.Scripts }
    if ($Fields.ResolveMdm) { $out.ResolveMdm = $true }
    return ($out | ConvertTo-Json -Depth 4)
}

# Names of the installer folders (ones holding setup.exe) on $Roots, as a profile's Installers list names them.
function Get-InstallerFolderNames([string[]]$Roots, [int]$Depth = 4) {
    $names = foreach ($root in @($Roots | Where-Object { $_ })) {
        Get-ChildItem -LiteralPath $root -Filter 'setup.exe' -File -Recurse -Depth $Depth -ErrorAction SilentlyContinue |
            ForEach-Object { Split-Path -Leaf $_.DirectoryName } | Where-Object { $_ -and $_ -notmatch ':\\?$' }
    }
    return @($names | Sort-Object -Unique)
}

# One row per thing the profile asks for, in Run all order, each with the page that does it and whether it is done
# ($null when it can't be told, such as the clock sync). $Facts: Photographer (the toolkit's saved copy), TimeZone,
# ComputerName (after a pending rename), RunningName, LogMeIn, CaptureSources (installer folder names), Users (local
# user names), Scripts (name -> On/Off/Not installed), ResolveMdm.
function Get-SetupSteps($SiteProfile, [hashtable]$Facts) {
    $steps = New-Object System.Collections.Generic.List[object]
    function Add-Step([string]$Kind, [string]$Step, [string]$Target, $Done, [string]$Page, $Data) {
        $steps.Add([pscustomobject]@{ Kind = $Kind; Step = $Step; Target = $Target; Done = $Done; Page = $Page; Data = $Data })
    }
    if (-not $SiteProfile) { return @() }
    $p = $SiteProfile
    if ($p.ComputerName) { Add-Step 'ComputerName' 'Computer name' $p.ComputerName ($Facts.ComputerName -eq $p.ComputerName) 'Computer' }
    if ($p.PhotographerPassword) {
        Add-Step 'Photographer' 'Photographer password' $p.PhotographerPassword ($Facts.Photographer -ceq $p.PhotographerPassword) 'Computer'
    }
    if ($p.TimeZone) {
        Add-Step 'TimeZone' 'Time zone' $p.TimeZone ($Facts.TimeZone -eq $p.TimeZone) 'Computer'
        Add-Step 'SyncTime' 'Sync time' 'Internet time server' $null 'Computer'
    }
    # Done once Windows runs under the new name; Run All carries on by itself after this restart.
    if ($p.ComputerName) { Add-Step 'Restart' 'Restart' 'Finish the rename' ($Facts.RunningName -eq $p.ComputerName) 'Computer' }
    if ($p.Sponsor) { Add-Step 'LogMeIn' 'LogMeIn' $p.Sponsor ([bool]$Facts.LogMeIn) 'Remote Access' }
    foreach ($i in $p.Installers) { Add-Step 'Capture' 'Capture' $i (@($Facts.CaptureSources) -contains $i) 'Capture' }
    foreach ($u in $p.Users) { Add-Step 'User' 'Site user' "$($u.Username) ($($u.FullName))" (@($Facts.Users) -contains $u.Username) 'Users' $u }
    foreach ($name in $p.Scripts.Keys) {
        $want = if ($p.Scripts[$name]) { 'On' } else { 'Off' }
        # Windows PowerShell can't index $null, so a missing Scripts fact needs a guard.
        $have = if ($Facts.Scripts) { [string]$Facts.Scripts[$name] } else { '' }
        $done = ($have -eq $want) -or ($want -eq 'Off' -and $have -eq 'Not installed')
        Add-Step 'Script' $name $want $done 'Scripts' $name
    }
    if ($p.ResolveMdm) { Add-Step 'ResolveMdm' 'Resolve MDM' 'Enroll' ([bool]$Facts.ResolveMdm) 'Remote Access' }
    return $steps.ToArray()
}
