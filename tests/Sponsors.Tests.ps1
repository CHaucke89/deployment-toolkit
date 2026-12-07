BeforeAll {
    . (Join-Path $PSScriptRoot '../src/lib/Sponsors.ps1')
    $missing = Join-Path $TestDrive 'missing.csv'
}

Describe 'Get-Sponsors' {
    It 'uses the embedded copy when the file is missing, trimmed, sorted and without blank rows' {
        $sp = @(Get-Sponsors -Path $missing -EmbeddedCsv "Sponsor,DeployID`n Zeta ,2`nAlpha, 1 `nNoId,`n,3")
        $sp.Count | Should -Be 2
        $sp[0].Sponsor | Should -BeExactly 'Alpha'
        $sp[0].DeployID | Should -BeExactly '1'
        $sp[1].Sponsor | Should -BeExactly 'Zeta'
    }

    It 'prefers the external file over the embedded copy' {
        $file = Join-Path $TestDrive 'sponsors.csv'
        Set-Content -LiteralPath $file -Value 'Sponsor,DeployID', 'External,9'
        $sp = @(Get-Sponsors -Path $file -EmbeddedCsv "Sponsor,DeployID`nEmbedded,1")
        $sp.Count | Should -Be 1
        $sp[0].Sponsor | Should -BeExactly 'External'
    }

    It 'returns an empty list when there is neither' {
        @(Get-Sponsors -Path $missing -EmbeddedCsv $null).Count | Should -Be 0
    }
}
