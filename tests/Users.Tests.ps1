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
