BeforeAll {
    . (Join-Path $PSScriptRoot '../src/lib/Preflight.ps1')
    function New-Facts([hashtable]$Change = @{}) {
        $f = @{ ScriptsFolder = $true; MdmPackage = $true; SponsorCount = 3; Internet = $true; UsbDrives = 1
                CaptureCount = 0; FreeGB = 80; RestartPending = $false }
        foreach ($k in $Change.Keys) { $f[$k] = $Change[$k] }
        return $f
    }
}

Describe 'Get-PreflightIssues' {
    It 'is empty when nothing is missing' {
        @(Get-PreflightIssues (New-Facts)).Count | Should -Be 0
    }

    It 'lists every problem in setup order with its page' {
        $issues = @(Get-PreflightIssues (New-Facts @{ RestartPending = $true; Internet = $false; FreeGB = 12.5
            SponsorCount = 0; ScriptsFolder = $false; MdmPackage = $false; UsbDrives = 0 }))
        $issues.Page | Should -Be @('Computer', '', '', 'Remote Access', 'Scripts', 'Capture')
        $issues[2].Text | Should -BeLike 'Only 12.5 GB free*'
    }

    It 'reports a missing .ppkg only when the Scripts folder exists' {
        $issues = @(Get-PreflightIssues (New-Facts @{ MdmPackage = $false }))
        $issues.Count | Should -Be 1
        $issues[0].Text | Should -BeLike '*Provisioning.ppkg*'
    }

    It 'needs no USB drive once Capture is installed' {
        @(Get-PreflightIssues (New-Facts @{ UsbDrives = 0; CaptureCount = 1 })).Count | Should -Be 0
    }

    It 'skips the disk check when free space is unknown' {
        @(Get-PreflightIssues (New-Facts @{ FreeGB = $null })).Count | Should -Be 0
    }
}
