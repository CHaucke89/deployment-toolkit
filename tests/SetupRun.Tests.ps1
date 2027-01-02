BeforeAll {
    $script:DataDir = $TestDrive
    . (Join-Path $PSScriptRoot '../src/lib/SetupRun.ps1')
}

Describe 'Get-ExitResult' {
    It '<Code> -> Ok <Ok>, Restart <Restart>' -ForEach @(
        @{ Code = 0; Ok = $true; Restart = $false }
        @{ Code = 3010; Ok = $true; Restart = $true }
        @{ Code = 1641; Ok = $true; Restart = $true }
        @{ Code = 1618; Ok = $false; Restart = $false }
        @{ Code = 5; Ok = $false; Restart = $false }
    ) {
        $r = Get-ExitResult $Code
        $r.Ok | Should -Be $Ok
        $r.Restart | Should -Be $Restart
    }
}

Describe 'Find-InstallerFolder' {
    It 'finds a folder by name only when it holds setup.exe' {
        $usb = New-Item (Join-Path $TestDrive 'usb/Studies/Study A') -ItemType Directory -Force
        New-Item (Join-Path $TestDrive 'usb/Study B') -ItemType Directory -Force | Out-Null
        Set-Content (Join-Path $usb 'setup.exe') ''
        Find-InstallerFolder 'Study A' @((Join-Path $TestDrive 'usb')) | Should -Be $usb.FullName
        Find-InstallerFolder 'Study B' @((Join-Path $TestDrive 'usb')) | Should -BeNullOrEmpty
    }
}

Describe 'Invoke-SetupStep Photographer' {
    It 'sets the password and notes a copy that could not be saved' {
        function Set-PhotographerPassword([string]$Password) { $script:setTo = $Password; '' }
        $r = Invoke-SetupStep ([pscustomobject]@{ Kind = 'Photographer'; Target = 'sunflower' }) @{}
        $script:setTo | Should -BeExactly 'sunflower'
        $r.Ok | Should -BeTrue
        $r.Text | Should -BeExactly 'Done'
        function Set-PhotographerPassword([string]$Password) { 'Access denied' }
        (Invoke-SetupStep ([pscustomobject]@{ Kind = 'Photographer'; Target = 'sunflower' }) @{}).Text | Should -Match 'Access denied'
    }
}

Describe 'Invoke-SetupSteps' {
    BeforeAll {
        # Stand-in for the real steps: each step's Data says how it ends.
        function Invoke-SetupStep($Step, $Context) {
            if ($Step.Data -eq 'throw') { throw 'boom' }
            New-StepResult ($Step.Data -ne 'fail') $Step.Data ($Step.Data -eq 'restart') ($Step.Data -eq 'reboot')
        }
        function New-Steps([string[]]$Outcomes) { @($Outcomes | ForEach-Object { [pscustomobject]@{ Data = $_ } }) }
    }

    It 'runs every step and notes a restart' {
        $state = @{ Results = @{}; Restart = $false }
        Invoke-SetupSteps $state (New-Steps 'ok', 'restart', 'ok') @{}
        $state.Results.Count | Should -Be 3
        $state.Restart | Should -BeTrue
        $state.Current | Should -Be -1
    }

    It 'stops at the first step that fails or throws' {
        $state = @{ Results = @{}; Restart = $false }
        Invoke-SetupSteps $state (New-Steps 'ok', 'fail', 'ok') @{}
        $state.Results.Count | Should -Be 2
        $state = @{ Results = @{}; Restart = $false }
        Invoke-SetupSteps $state (New-Steps 'throw', 'ok') @{}
        $state.Results.Count | Should -Be 1
        $state.Results[0].Text | Should -BeExactly 'boom'
    }

    It 'stops after a step that restarts the computer now' {
        $state = @{ Results = @{}; Restart = $false; Reboot = $false }
        Invoke-SetupSteps $state (New-Steps 'ok', 'reboot', 'ok') @{}
        $state.Results.Count | Should -Be 2
        $state.Reboot | Should -BeTrue
    }
}

Describe 'Test-CaptureReady' {
    BeforeAll {
        # Results: one letter per finished step, o = ok, f = failed.
        function Test-Ready([string[]]$Kinds, [string]$Results, [bool]$Restart = $false) {
            $state = @{ Restart = $Restart; Results = @{} }
            for ($i = 0; $i -lt $Results.Length; $i++) { $state.Results[$i] = New-StepResult ($Results[$i] -eq 'o') '' }
            Test-CaptureReady $state @($Kinds | ForEach-Object { [pscustomobject]@{ Kind = $_ } })
        }
    }

    It 'is ready while the steps after Capture still run' {
        Test-Ready 'LogMeIn', 'Capture', 'ResolveMdm' 'o' | Should -BeFalse
        Test-Ready 'LogMeIn', 'Capture', 'ResolveMdm' 'oo' | Should -BeTrue
        Test-Ready 'LogMeIn', 'Capture', 'ResolveMdm' 'oof' | Should -BeTrue
    }

    It 'waits for the last installer' {
        Test-Ready 'Capture', 'Capture', 'ResolveMdm' 'o' | Should -BeFalse
        Test-Ready 'Capture', 'Capture', 'ResolveMdm' 'oo' | Should -BeTrue
    }

    It 'is not ready after a failed install, with a restart pending or without Capture' {
        Test-Ready 'Capture', 'ResolveMdm' 'f' | Should -BeFalse
        Test-Ready 'Capture', 'ResolveMdm' 'o' $true | Should -BeFalse
        Test-Ready 'LogMeIn', 'ResolveMdm' 'oo' | Should -BeFalse
    }
}

Describe 'Setup resume note' {
    It 'gives the profile path once' {
        $file = Join-Path $TestDrive 'data/setup-resume.json'
        Save-SetupResume 'E:\site-profile.json' $file
        Read-SetupResume $file | Should -BeExactly 'E:\site-profile.json'
        Test-Path $file | Should -BeFalse
        Read-SetupResume $file | Should -BeNullOrEmpty
    }

    It 'ignores an old note' {
        $file = Join-Path $TestDrive 'old.json'
        @{ ProfilePath = 'E:\site-profile.json'; Saved = (Get-Date).AddDays(-2).ToString('o') } | ConvertTo-Json | Set-Content $file
        Read-SetupResume $file | Should -BeNullOrEmpty
        Test-Path $file | Should -BeFalse
    }
}
