# Checks for a newer toolkit release in the background; Shell.ps1 shows it in the header.
# ReleaseApi returns {tag_name, html_url}: the GitHub latest-release API, or the version gist release.yml writes.

$script:ReleaseApi = 'https://gist.githubusercontent.com/CHaucke89/94020f9a3ad4687c2c8e8299fe819999/raw/cdt-version.json'

# True when release tag $Tag (v3.0.2) is newer than file version $Current (3.0.1.5). Missing parts count as 0.
function Test-NewerRelease([string]$Tag, [string]$Current) {
    $parts = @()
    foreach ($s in ($Tag -replace '^v', ''), $Current) {
        $v = $null
        if (-not [version]::TryParse($s, [ref]$v)) { return $false }
        $parts += New-Object version($v.Major, $v.Minor, [math]::Max($v.Build, 0), [math]::Max($v.Revision, 0))
    }
    return $parts[0] -gt $parts[1]
}

# Requests the latest release on a background task (ui\Background.ps1); $OnDone reads State.Tag and State.Url.
# A private repo answers 404 (401/403 when refused or rate limited), so those set State.Unavailable to the status code instead of an error.
function Start-ReleaseCheck([scriptblock]$OnDone) {
    return Start-BackgroundTask -ArgumentList $script:ReleaseApi -OnDone $OnDone -Work {
        param($State, $Uri)
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        try {
            $r = Invoke-RestMethod -Uri $Uri -TimeoutSec 5 -Headers @{ 'User-Agent' = 'DeployToolkit' } -ErrorAction Stop
        } catch [System.Net.WebException] {
            $code = 0
            if ($_.Exception.Response) { $code = [int]$_.Exception.Response.StatusCode }
            if ($code -notin 401, 403, 404) { throw }
            $State.Unavailable = $code
            return
        }
        # Gist raw files are served as text/plain, which Windows PowerShell returns unparsed.
        if ($r -is [string]) { $r = $r | ConvertFrom-Json }
        $State.Tag = [string]$r.tag_name
        $State.Url = [string]$r.html_url
    }
}
