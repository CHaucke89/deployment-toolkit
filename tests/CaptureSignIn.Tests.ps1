BeforeAll {
    . (Join-Path $PSScriptRoot '../src/lib/CaptureSignIn.ps1')
    function New-Install([string]$Name) { [pscustomobject]@{ Name = $Name; Exe = "C:\$Name\Capture.exe" } }
}

Describe 'Select-CaptureInstall' {
    BeforeAll {
        $installs = @(New-Install 'Capture v6.1.0'; New-Install 'Capture v6.10.2'; New-Install 'Capture v6.9.0')
    }

    It 'picks the version asked for' {
        (Select-CaptureInstall $installs 'v6.9.0').Name | Should -Be 'Capture v6.9.0'
    }

    It 'picks the newest by version number, not by name' {
        (Select-CaptureInstall $installs).Name | Should -Be 'Capture v6.10.2'
    }

    It 'falls back to the newest when the version is not installed' {
        (Select-CaptureInstall $installs 'v5.0.0').Name | Should -Be 'Capture v6.10.2'
    }

    It 'returns nothing when Capture is not installed' {
        Select-CaptureInstall @() 'v6.1.0' | Should -BeNullOrEmpty
    }
}

Describe 'Get-CaptureVersionNumber' {
    It 'reads <Name>' -ForEach @(
        @{ Name = 'Capture v6.1.0'; Expected = '6.1.0' }
        @{ Name = 'Capture v6.1.0.0'; Expected = '6.1.0.0' }
        @{ Name = 'Capture'; Expected = '0.0' }
    ) {
        Get-CaptureVersionNumber $Name | Should -Be ([version]$Expected)
    }
}

Describe 'Invoke-CaptureSignIn' {
    It 'reports a Capture that cannot start' {
        $state = @{}
        Invoke-CaptureSignIn (Join-Path $TestDrive 'missing.exe') 'PC-1\trainer' $state 5
        $state.Outcome | Should -Be 'NotOpened'
        $state.LastError | Should -Not -BeNullOrEmpty
    }

    It 'stops when Capture is closed before the sign-in page shows' {
        $state = @{}
        Invoke-CaptureSignIn (Join-Path $env:SystemRoot 'System32\whoami.exe') 'PC-1\trainer' $state 30
        $state.Outcome | Should -Be 'Closed'
    }
}

Describe 'New-CaptureSignInScript' {
    It 'is a script that defines the sign-in and calls it with quoted values' {
        $text = New-CaptureSignInScript "C:\O'Brien\Capture.exe" 'PC-1\trainer'
        $errors = $null
        [void][System.Management.Automation.Language.Parser]::ParseInput($text, [ref]$null, [ref]$errors)
        $errors | Should -BeNullOrEmpty
        $text | Should -Match 'function Invoke-CaptureSignIn \{'
        $text | Should -Match ([regex]::Escape("Invoke-CaptureSignIn 'C:\O''Brien\Capture.exe' 'PC-1\trainer' `$s"))
    }
}
