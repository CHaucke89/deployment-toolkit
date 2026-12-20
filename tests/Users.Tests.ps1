BeforeAll {
    $script:DataDir = $TestDrive
    . (Join-Path $PSScriptRoot '../src/lib/Users.ps1')
}

Describe 'Test-ProtectedUser' {
    It 'protects <_>' -ForEach 'Site Photographer', 'SharedAdmin', 'Administrator', 'sharedadmin' {
        Test-ProtectedUser $_ | Should -BeTrue
    }

    It 'protects the signed-in account' {
        Test-ProtectedUser $env:USERNAME | Should -BeTrue
    }

    It 'does not protect site users' {
        Test-ProtectedUser 'jdoe' | Should -BeFalse
    }
}

Describe 'Get-TrainerLogin' {
    It 'prefixes the computer name' {
        Get-TrainerLogin 'ABC123X045-1' | Should -Be 'ABC123X045-1\trainer'
    }

    It 'defaults to this computer' {
        Get-TrainerLogin | Should -Be "$env:COMPUTERNAME\trainer"
    }
}
