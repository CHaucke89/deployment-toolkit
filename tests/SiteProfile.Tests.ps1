BeforeAll {
    . (Join-Path $PSScriptRoot '../src/lib/Validation.ps1')
    . (Join-Path $PSScriptRoot '../src/lib/SiteProfile.ps1')
    function Read-Profile([string]$Json) {
        ConvertFrom-SiteProfile $Json 'ABC1234' @('Eastern Standard Time') @('Acme') @('BGInfo', 'Reboot script')
    }
}

Describe 'Expand-ComputerName' {
    It 'puts the service tag in place of {Serial}' {
        Expand-ComputerName 'EXC-CAP-{Serial}' 'ABC1234' | Should -BeExactly 'EXC-CAP-ABC1234'
    }

    It 'keeps the end of a long tag so the name fits in 15 characters' {
        Expand-ComputerName 'EXC-CAP-{Serial}' '0000-0012-3694-1244' | Should -BeExactly 'EXC-CAP-6941244'
    }

    It 'leaves a name without {Serial} alone' {
        Expand-ComputerName 'FRONT-DESK' 'ABC1234' | Should -BeExactly 'FRONT-DESK'
    }
}

Describe 'Get-SiteProfileFileName' {
    It 'names the file after the computer' {
        Get-SiteProfileFileName 'abc123x045-1' | Should -BeExactly 'ABC123X045-1.json'
    }

    It 'falls back to site-profile.json without a plain computer name' {
        Get-SiteProfileFileName '' | Should -BeExactly 'site-profile.json'
        Get-SiteProfileFileName 'EXC-{Serial}' | Should -BeExactly 'site-profile.json'
    }
}

Describe 'Find-SiteProfile' {
    It 'prefers the toolkit folder over a USB drive' {
        $toolkit = New-Item (Join-Path $TestDrive 'toolkit') -ItemType Directory
        $usb = New-Item (Join-Path $TestDrive 'usb') -ItemType Directory
        Set-Content (Join-Path $usb 'site-profile.json') '{}'
        Find-SiteProfile $toolkit.FullName @($usb.FullName) | Should -Be (Join-Path $usb.FullName 'site-profile.json')
        Set-Content (Join-Path $toolkit 'site-profile.json') '{}'
        Find-SiteProfile $toolkit.FullName @($usb.FullName) | Should -Be (Join-Path $toolkit.FullName 'site-profile.json')
    }

    It "prefers this computer's own profile" {
        $usb = New-Item (Join-Path $TestDrive 'own') -ItemType Directory
        Set-Content (Join-Path $usb 'site-profile.json') '{}'
        Set-Content (Join-Path $usb 'ABC123X045-1.json') '{}'
        Set-Content (Join-Path $usb 'ABC123X045-2.json') '{}'
        Find-SiteProfile '' @($usb.FullName) 'ABC123X045-2' | Should -Be (Join-Path $usb.FullName 'ABC123X045-2.json')
    }

    It 'returns every study profile when none is this computer''s' {
        $usb = New-Item (Join-Path $TestDrive 'many') -ItemType Directory
        Set-Content (Join-Path $usb 'settings.json') '{}'
        Set-Content (Join-Path $usb 'ABC123X045-1.json') '{}'
        @(Find-SiteProfile '' @($usb.FullName) 'DESKTOP-1234').Count | Should -Be 1
        Set-Content (Join-Path $usb 'ABC123X045-2.json') '{}'
        @(Find-SiteProfile '' @($usb.FullName) 'DESKTOP-1234').Count | Should -Be 2
    }

    It 'counts each profile once when the toolkit runs from the USB drive' {
        $usb = New-Item (Join-Path $TestDrive 'same') -ItemType Directory
        1..7 | ForEach-Object { Set-Content (Join-Path $usb "ABC123X045-$_.json") '{}' }
        @(Find-SiteProfile $usb.FullName @($usb.FullName) 'DESKTOP-1234').Count | Should -Be 7
    }

    It 'uses the toolkit folder''s copy of a profile that is also on the USB drive' {
        $toolkit = New-Item (Join-Path $TestDrive 'copy') -ItemType Directory
        $usb = New-Item (Join-Path $TestDrive 'original') -ItemType Directory
        foreach ($dir in $toolkit, $usb) { Set-Content (Join-Path $dir 'ABC123X045-1.json') '{}' }
        Find-SiteProfile $toolkit.FullName @($usb.FullName) 'DESKTOP-1234' | Should -Be (Join-Path $toolkit.FullName 'ABC123X045-1.json')
    }

    It 'is $null when there is no profile' {
        Find-SiteProfile (Join-Path $TestDrive 'none') @() | Should -BeNullOrEmpty
    }
}

Describe 'ConvertFrom-SiteProfile' {
    It 'reads every field' {
        $r = Read-Profile '{"Site":"045","ComputerName":"EXC-{Serial}","TimeZone":"Eastern Standard Time",
            "Sponsor":"Acme","Installers":["Study (v6.1.0)"],"Users":[{"Prefix":"Dr.","First":"Jane","Last":"Doe"}],
            "Scripts":{"BGInfo":true,"Reboot script":false},"ResolveMdm":true}'
        $r.Problems | Should -BeNullOrEmpty
        $p = $r.Profile
        $p.Site | Should -BeExactly '045'
        $p.ComputerName | Should -BeExactly 'EXC-ABC1234'
        $p.TimeZone | Should -BeExactly 'Eastern Standard Time'
        $p.Sponsor | Should -BeExactly 'Acme'
        $p.Installers | Should -Be @('Study (v6.1.0)')
        $p.Users[0].Username | Should -BeExactly 'jdoe'
        $p.Users[0].FullName | Should -BeExactly 'Dr. Jane Doe'
        $p.Scripts['BGInfo'] | Should -BeTrue
        $p.Scripts['Reboot script'] | Should -BeFalse
        $p.ResolveMdm | Should -BeTrue
    }

    It 'lists what it cannot use and keeps the rest' {
        $r = Read-Profile '{"TimeZone":"Mars","Sponsor":"Nobody","ComputerName":"-bad-","Users":[{"First":"Bob"}],
            "Scripts":{"Nope":true},"Color":"blue","Site":"Kept"}'
        $r.Problems.Count | Should -Be 6
        $r.Profile.Site | Should -BeExactly 'Kept'
        $r.Profile.TimeZone | Should -BeNullOrEmpty
        $r.Profile.Sponsor | Should -BeNullOrEmpty
        $r.Profile.ComputerName | Should -BeNullOrEmpty
        $r.Profile.Scripts.Count | Should -Be 0
        @($r.Profile.Users).Count | Should -Be 0
    }

    It 'normalizes the Site Photographer password like the Computer page' {
        $r = Read-Profile '{"PhotographerPassword":"Sun Flower 42!"}'
        $r.Problems | Should -BeNullOrEmpty
        $r.Profile.PhotographerPassword | Should -BeExactly 'sunflower'
    }

    It 'flags a Site Photographer password with no letters' {
        $r = Read-Profile '{"PhotographerPassword":"1234"}'
        $r.Problems | Should -Be @('Site Photographer password needs at least one letter')
        $r.Profile.PhotographerPassword | Should -BeExactly ''
    }

    It 'rejects a file that is not a JSON object' {
        (Read-Profile '{bad').Profile | Should -BeNullOrEmpty
        (Read-Profile '[1]').Problems | Should -Be @('Expected { ... } at the top of the file')
    }

    It 'does not quote a broken file, which may hold a password' {
        $r = Read-Profile '{"PhotographerPassword":"sunflower" "Site":"045"}'
        $r.Profile | Should -BeNullOrEmpty
        $r.Problems | Should -Be @('Not valid JSON. Check for a missing comma, quote or bracket.')
    }
}

Describe 'Get-SetupSteps' {
    BeforeAll {
        $siteProfile = (Read-Profile '{"ComputerName":"EXC-{Serial}","TimeZone":"Eastern Standard Time","Sponsor":"Acme",
            "Installers":["Study A","Study B"],"Users":[{"First":"Jane","Last":"Doe"}],
            "Scripts":{"BGInfo":true,"Reboot script":false},"ResolveMdm":true}').Profile
    }

    It 'lists the steps in Run all order with their pages' {
        $steps = @(Get-SetupSteps $siteProfile @{})
        $steps.Kind | Should -Be @('ComputerName', 'TimeZone', 'SyncTime', 'Restart', 'LogMeIn', 'Capture', 'Capture', 'User',
            'Script', 'Script', 'ResolveMdm')
        $steps[5].Page | Should -BeExactly 'Capture'
        $steps[2].Done | Should -BeNullOrEmpty
    }

    It 'marks what this computer already has as done' {
        $facts = @{ TimeZone = 'Eastern Standard Time'; ComputerName = 'EXC-ABC1234'; RunningName = 'DESKTOP-1'; LogMeIn = $true
                    CaptureSources = @('Study A'); Users = @('jdoe'); Scripts = @{ 'BGInfo' = 'Off'; 'Reboot script' = 'Not installed' }
                    ResolveMdm = $false }
        $done = @(Get-SetupSteps $siteProfile $facts | ForEach-Object { $_.Done })
        $done | Should -Be @($true, $true, $null, $false, $true, $true, $false, $true, $false, $true, $false)
    }

    It 'needs no restart once Windows runs under the new name' {
        $restart = Get-SetupSteps $siteProfile @{ RunningName = 'exc-abc1234' } | Where-Object { $_.Kind -eq 'Restart' }
        $restart.Done | Should -BeTrue
    }

    It 'sets the Site Photographer password after the rename' {
        $p = (Read-Profile '{"ComputerName":"EXC-{Serial}","PhotographerPassword":"sunflower","TimeZone":"Eastern Standard Time"}').Profile
        $steps = @(Get-SetupSteps $p @{ Photographer = 'sunflower' })
        $steps.Kind | Should -Be @('ComputerName', 'Photographer', 'TimeZone', 'SyncTime', 'Restart')
        $steps[1].Target | Should -BeExactly 'sunflower'
        $steps[1].Page | Should -BeExactly 'Computer'
        $steps[1].Done | Should -BeTrue
        (Get-SetupSteps $p @{ Photographer = 'tulip' })[1].Done | Should -BeFalse
    }

    It 'is empty without a profile' {
        @(Get-SetupSteps $null @{}).Count | Should -Be 0
    }
}

Describe 'New-StudyComputerName' {
    It 'joins the billing code and site number' {
        New-StudyComputerName ' abc123 ' '045' | Should -BeExactly 'ABC123X045-1'
    }

    It 'uses the laptop number for a replacement' {
        New-StudyComputerName 'ABC123' '045' '2' | Should -BeExactly 'ABC123X045-2'
    }

    It 'is empty until both are given' {
        New-StudyComputerName 'ABC123' '' | Should -BeExactly ''
    }
}

Describe 'Split-StudyComputerName' {
    It 'takes the site number after the last X' {
        $r = Split-StudyComputerName 'ABX12X045-2'
        $r.BillingCode | Should -BeExactly 'ABX12'
        $r.SiteNumber | Should -BeExactly '045'
        $r.Laptop | Should -BeExactly '2'
    }

    It 'is $null for another kind of name' {
        Split-StudyComputerName 'FRONT-DESK' | Should -BeNullOrEmpty
    }
}

Describe 'Get-SiteProfileFields and ConvertTo-SiteProfileJson' {
    It 'round-trips every field' {
        $json = '{"Site":"045","ComputerName":"ABC123X045-1","TimeZone":"Eastern Standard Time","Sponsor":"Acme",
            "Installers":["Study (v6.1.0)"],"Users":[{"Prefix":"Dr.","First":"Jane","Last":"Doe"}],
            "Scripts":{"BGInfo":true,"Reboot script":false},"ResolveMdm":true,"PhotographerPassword":"sunflower"}'
        $out = ConvertTo-SiteProfileJson (Get-SiteProfileFields $json)
        $r = Read-Profile $out
        $r.Problems | Should -BeNullOrEmpty
        $r.Profile.Site | Should -BeExactly '045'
        $r.Profile.ComputerName | Should -BeExactly 'ABC123X045-1'
        $r.Profile.TimeZone | Should -BeExactly 'Eastern Standard Time'
        $r.Profile.Sponsor | Should -BeExactly 'Acme'
        $r.Profile.Installers | Should -Be @('Study (v6.1.0)')
        $r.Profile.Users[0].FullName | Should -BeExactly 'Dr. Jane Doe'
        $r.Profile.Scripts['BGInfo'] | Should -BeTrue
        $r.Profile.Scripts['Reboot script'] | Should -BeFalse
        $r.Profile.ResolveMdm | Should -BeTrue
        $r.Profile.PhotographerPassword | Should -BeExactly 'sunflower'
    }

    It 'leaves out empty fields and keeps one installer as a list' {
        $fields = [pscustomobject]@{ Site = ' '; ComputerName = ''; Installers = @('One'); Users = @(); Scripts = [ordered]@{}; ResolveMdm = $false }
        $raw = ConvertTo-SiteProfileJson $fields | ConvertFrom-Json
        @($raw.PSObject.Properties.Name) | Should -Be @('Installers')
        (ConvertTo-SiteProfileJson $fields) | Should -Match '\[\s*"One"\s*\]'
    }

    It 'is $null for text that is not a JSON object' {
        Get-SiteProfileFields '[1]' | Should -BeNullOrEmpty
        Get-SiteProfileFields '{bad' | Should -BeNullOrEmpty
    }

    It 'reads a file, and is $null for one that is missing' {
        $file = Join-Path $TestDrive 'site-profile.json'
        Set-Content -LiteralPath $file -Value '{"Site":"045"}'
        (Read-SiteProfileFields $file).Site | Should -BeExactly '045'
        Read-SiteProfileFields (Join-Path $TestDrive 'none.json') | Should -BeNullOrEmpty
    }
}

Describe 'Get-InstallerFolderNames' {
    It 'lists folders that hold setup.exe' {
        $usb = Join-Path $TestDrive 'usb'
        New-Item (Join-Path $usb 'Studies\Study A') -ItemType Directory | Out-Null
        New-Item (Join-Path $usb 'Other') -ItemType Directory | Out-Null
        Set-Content (Join-Path $usb 'Studies\Study A\setup.exe') ''
        Get-InstallerFolderNames @($usb) | Should -Be @('Study A')
    }
}
