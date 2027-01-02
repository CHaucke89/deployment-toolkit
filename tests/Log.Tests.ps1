BeforeAll {
    # Log.ps1 writes a run header when loaded, so take only its functions.
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot '../src/lib/Log.ps1'), [ref]$null, [ref]$null)
    foreach ($fn in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
        . ([scriptblock]::Create($fn.Extent.Text))
    }
}

Describe 'Write-Log' {
    BeforeEach {
        $script:LogDir = Join-Path $TestDrive 'Logs'
        $script:LogFile = Join-Path $script:LogDir 'test.log'
        $script:LogMaxBytes = 5MB
        Remove-Item -LiteralPath $script:LogDir -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'creates the folder and writes a timestamped line with the level' {
        Write-Log 'Renamed the computer' 'warn'
        Get-Content -LiteralPath $script:LogFile | Should -MatchExactly '^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d \[WARN\] Renamed the computer$'
    }

    It 'replaces every secret with ****' {
        Write-Log 'Set password hunter2 for jdoe (was letmein, now hunter2)' -Secret 'hunter2', 'letmein', ''
        $line = Get-Content -LiteralPath $script:LogFile
        $line | Should -Match 'Set password \*\*\*\* for jdoe \(was \*\*\*\*, now \*\*\*\*\)$'
        $line | Should -Not -Match 'hunter2|letmein'
    }

    It 'joins lines with " | "' {
        Write-Log "first`r`nsecond`nthird"
        @(Get-Content -LiteralPath $script:LogFile).Count | Should -Be 1
        Get-Content -LiteralPath $script:LogFile | Should -Match 'first \| second \| third$'
    }

    It 'moves a full log to .1.log and starts a new one' {
        $script:LogMaxBytes = 10
        Write-Log 'old entry'
        Write-Log 'new entry'
        Get-Content -LiteralPath (Join-Path $script:LogDir 'DeployToolkit.1.log') | Should -Match 'old entry$'
        Get-Content -LiteralPath $script:LogFile | Should -Match 'new entry$'
    }

    It 'never throws' {
        Set-Content -LiteralPath $script:LogDir -Value 'a file where the folder should be'
        { Write-Log 'nowhere to go' } | Should -Not -Throw
    }
}

Describe 'Get-LogLevel' {
    It '<Icon> -> <Level>' -ForEach @(
        @{ Icon = 'Error'; Level = 'ERROR' }
        @{ Icon = 'Warning'; Level = 'WARN' }
        @{ Icon = 'Information'; Level = 'INFO' }
        @{ Icon = ''; Level = 'INFO' }
    ) {
        Get-LogLevel $Icon | Should -BeExactly $Level
    }
}
