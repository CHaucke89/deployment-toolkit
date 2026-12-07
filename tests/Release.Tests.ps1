BeforeAll {
    . (Join-Path $PSScriptRoot '../src/lib/Release.ps1')
}

Describe 'Test-NewerRelease' {
    It '<Tag> vs <Current> -> <Newer>' -ForEach @(
        @{ Tag = 'v3.0.2'; Current = '3.0.1.5'; Newer = $true }
        @{ Tag = 'v3.1'; Current = '3.0.9.9'; Newer = $true }
        @{ Tag = '3.0.2'; Current = '3.0.1.0'; Newer = $true }
        @{ Tag = 'v3.0.1'; Current = '3.0.1.5'; Newer = $false }
        @{ Tag = 'v3.0.1'; Current = '3.0.1.0'; Newer = $false }
        @{ Tag = 'v3.0.1'; Current = '3.0.1'; Newer = $false }
        @{ Tag = 'v2.9.9'; Current = '3.0.0.0'; Newer = $false }
        @{ Tag = 'beta'; Current = '3.0.0.0'; Newer = $false }
        @{ Tag = 'v3.0.2'; Current = 'script'; Newer = $false }
        @{ Tag = ''; Current = '3.0.0.0'; Newer = $false }
    ) {
        Test-NewerRelease $Tag $Current | Should -Be $Newer
    }
}
