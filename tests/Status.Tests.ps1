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

Describe 'Get-PageStates' {
    It 'keeps the worst state per page and skips checks with no page' {
        $s = Get-PageStates @{ BitLocker = 'Good'; LogMeIn = 'Bad'; 'Resolve MDM' = 'Warn'; 'Wi-Fi' = 'Warn'; 'Site users' = 'Good' } @()
        $s['Remote Access'] | Should -BeExactly 'Bad'
        $s['Users'] | Should -BeExactly 'Good'
        $s.Count | Should -Be 2
    }

    It 'warns on the Cleanup Tool when a protocol has no Site ID' {
        $set = [pscustomobject]@{ SiteID = '1001' }
        $unset = [pscustomobject]@{ SiteID = '' }
        (Get-PageStates @{} @($set))['Cleanup Tool'] | Should -BeExactly 'Good'
        (Get-PageStates @{} @($set, $unset))['Cleanup Tool'] | Should -BeExactly 'Warn'
        (Get-PageStates @{} $null).Count | Should -Be 0
    }

    It 'warns on the Cleanup Tool when a version needs cleanup, even with every Site ID set' {
        $set = [pscustomobject]@{ SiteID = '1001' }
        (Get-PageStates @{} @($set) 1)['Cleanup Tool'] | Should -BeExactly 'Warn'
        (Get-PageStates @{} @() 1)['Cleanup Tool'] | Should -BeExactly 'Warn'
        (Get-PageStates @{} @($set) 0)['Cleanup Tool'] | Should -BeExactly 'Good'
    }
}
