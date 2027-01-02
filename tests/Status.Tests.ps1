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

Describe 'Get-SignOff' {
    It 'puts trimmed initials before the date as DDMMMYYYY' {
        Get-SignOff ' AB ' ([datetime]'2026-12-05') | Should -BeExactly 'AB 05DEC2026'
    }

    It 'gives just the date without initials' {
        Get-SignOff '' ([datetime]'2026-12-29') | Should -BeExactly '29DEC2026'
    }

    It 'keeps English month names in another language' {
        $old = [System.Threading.Thread]::CurrentThread.CurrentCulture
        try {
            [System.Threading.Thread]::CurrentThread.CurrentCulture = 'de-DE'
            Get-SignOff 'AB' ([datetime]'2026-05-01') | Should -BeExactly 'AB 01MAY2026'
        } finally { [System.Threading.Thread]::CurrentThread.CurrentCulture = $old }
    }
}

Describe 'Add-NoSheetNote' {
    BeforeAll { $day = [datetime]'2026-12-31' }

    It 'fills in empty comments' {
        Add-NoSheetNote '' 'AB' $day | Should -BeExactly 'No user sheet provided. AB 31DEC2026'
    }

    It 'keeps comments already there, below the note' {
        Add-NoSheetNote "Line 1`r`nLine 2" 'AB' $day | Should -BeExactly "No user sheet provided. AB 31DEC2026`r`nLine 1`r`nLine 2"
    }

    It 'replaces an earlier note instead of adding a second' {
        $first = Add-NoSheetNote 'Line 1' 'AB' $day
        Add-NoSheetNote $first 'CD' $day.AddDays(1) | Should -BeExactly "No user sheet provided. CD 01JAN2027`r`nLine 1"
    }

    It 'keeps text typed after an earlier note' {
        Add-NoSheetNote 'No user sheet provided. AB 31DEC2026 Asked the PM.' 'AB' $day | Should -BeExactly "No user sheet provided. AB 31DEC2026`r`nAsked the PM."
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
