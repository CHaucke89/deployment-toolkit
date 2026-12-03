# Checks GitHub for a newer toolkit release in the background; Shell.ps1 shows it in the header.

$script:ReleaseApi = 'https://api.github.com/repos/CHaucke89/deployment-toolkit/releases/latest'

# True when release tag $Tag (v3.0.2) is newer than file version $Current (3.0.1.5). Missing parts count as 0.
function Test-NewerRelease([string]$Tag, [string]$Current) {
    $parts = foreach ($s in ($Tag -replace '^v', ''), $Current) {
        $v = $null
        if (-not [version]::TryParse($s, [ref]$v)) { return $false }
        New-Object version($v.Major, $v.Minor, [math]::Max($v.Build, 0), [math]::Max($v.Revision, 0))
    }
    return $parts[0] -gt $parts[1]
}

# Requests the latest release on a background task (ui\Background.ps1); $OnDone reads State.Tag and State.Url.
function Start-ReleaseCheck([scriptblock]$OnDone) {
    return Start-BackgroundTask -ArgumentList $script:ReleaseApi -OnDone $OnDone -Work {
        param($State, $Uri)
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $r = Invoke-RestMethod -Uri $Uri -TimeoutSec 5 -Headers @{ 'User-Agent' = 'DeployToolkit' } -ErrorAction Stop
        $State.Tag = [string]$r.tag_name
        $State.Url = [string]$r.html_url
    }
}
