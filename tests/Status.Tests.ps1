BeforeAll {
    . (Join-Path $PSScriptRoot '../src/lib/Status.ps1')
    $sso = [pscustomobject]@{ SSO = $true }
    $local = [pscustomobject]@{ SSO = $false }
}

Describe 'Get-BitLockerState' {
    It '"<Summary>" -> <State>' -ForEach @(
        @{ Summary = 'Encrypted'; State = 'Good' }
        @{ Summary = 'Encrypting (40%)'; State = 'Warn' }
        @{ Summary = 'Decrypting (10%)'; State = 'Warn' }
        @{ Summary = 'Encrypted, protection off'; State = 'Warn' }
        @{ Summary = 'Encrypted, no recovery key'; State = 'Warn' }
        @{ Summary = 'Not encrypted'; State = 'Bad' }
        @{ Summary = 'Unknown'; State = 'Bad' }
    ) {
        Get-BitLockerState $Summary | Should -BeExactly $State
    }
}

Describe 'Test-SsoOnly' {
    It 'is true when every protocol is SSO' {
        Test-SsoOnly @($sso, $sso) | Should -BeTrue
    }

    It 'is false for mixed, non-SSO, empty and $null' {
        Test-SsoOnly @($sso, $local) | Should -BeFalse
        Test-SsoOnly @($local) | Should -BeFalse
        Test-SsoOnly @() | Should -BeFalse
        Test-SsoOnly $null | Should -BeFalse
    }
}

Describe 'Get-SiteUsersState' {
    It 'is Good with users, whatever is installed' {
        Get-SiteUsersState 2 @($local) | Should -BeExactly 'Good'
        Get-SiteUsersState 1 @() | Should -BeExactly 'Good'
    }

    It 'is Good with no users when only SSO protocols are installed' {
        Get-SiteUsersState 0 @($sso) | Should -BeExactly 'Good'
    }

    It 'is Warn with no users otherwise' {
        Get-SiteUsersState 0 @($local) | Should -BeExactly 'Warn'
        Get-SiteUsersState 0 @($sso, $local) | Should -BeExactly 'Warn'
        Get-SiteUsersState 0 @() | Should -BeExactly 'Warn'
        Get-SiteUsersState 0 $null | Should -BeExactly 'Warn'
    }
}
