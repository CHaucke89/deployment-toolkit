BeforeAll {
    . (Join-Path $PSScriptRoot '../src/lib/Validation.ps1')
}

Describe 'Test-ComputerName' {
    It 'accepts <_>' -ForEach 'PC-01', 'A', 'abc123', 'ABCDEFGHIJKLMNO' {
        Test-ComputerName $_ | Should -BeTrue
    }

    It 'rejects "<_>"' -ForEach '', '-PC', 'PC-', '12345', 'ABCDEFGHIJKLMNOP', 'PC_01', 'PC 01', 'PC.01' {
        Test-ComputerName $_ | Should -BeFalse
    }
}

Describe 'ConvertTo-PhotographerPassword' {
    It 'turns "<In>" into "<Out>"' -ForEach @(
        @{ In = 'Sun Flower 42!'; Out = 'sunflower' }
        @{ In = 'ABC'; Out = 'abc' }
        @{ In = '1234 !?'; Out = '' }
        @{ In = ''; Out = '' }
    ) {
        ConvertTo-PhotographerPassword $In | Should -BeExactly $Out
    }
}

Describe 'ConvertTo-SiteUsername' {
    It 'turns "<First> <Last>" into "<Out>"' -ForEach @(
        @{ First = 'Jane'; Last = "O'Neil"; Out = 'joneil' }
        @{ First = 'Mary-Ann'; Last = 'Smith Jones'; Out = 'msmithjones' }
        @{ First = ' bob'; Last = 'LEE'; Out = 'blee' }
    ) {
        ConvertTo-SiteUsername $First $Last | Should -BeExactly $Out
    }

    It 'returns "" when "<First>" or "<Last>" has no letters' -ForEach @(
        @{ First = 'Jane'; Last = '' }
        @{ First = ''; Last = 'Doe' }
        @{ First = '123'; Last = 'Doe' }
    ) {
        ConvertTo-SiteUsername $First $Last | Should -BeExactly ''
    }
}

Describe 'Join-FullName' {
    It 'joins the parts that are set' {
        Join-FullName 'Dr.' 'Jane' 'Doe' | Should -BeExactly 'Dr. Jane Doe'
        Join-FullName '' 'Jane' 'Doe' | Should -BeExactly 'Jane Doe'
    }
}
