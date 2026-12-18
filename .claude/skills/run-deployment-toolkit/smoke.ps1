# Cross-platform smoke test (pwsh 7 on Linux/macOS/Windows). Needs no WinForms and changes nothing on the machine.
# Usage, from the repo root: pwsh -NoProfile -File .claude/skills/run-deployment-toolkit/smoke.ps1
# -Quick skips PSScriptAnalyzer (about 40 s), for the edit hook.
param([switch]$Quick)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$src  = Join-Path $root 'src'
$fail = 0
function Check([string]$Name, [bool]$Ok, [string]$Detail = '') {
    if ($Ok) { Write-Host "PASS $Name" } else { Write-Host "FAIL $Name $Detail"; $script:fail++ }
}

# 1. Every file parses, and uses nothing Windows PowerShell 5.1 can't parse (the app runs on 5.1).
$files = @(Get-ChildItem -LiteralPath $root -Recurse -Filter *.ps1 | Where-Object { $_.FullName -notmatch '[\\/]\.git[\\/]' })
foreach ($f in $files) {
    $tokens = $null; $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errors)
    $rel = $f.FullName.Substring($root.Length + 1)
    Check "parse $rel" ($errors.Count -eq 0) (($errors | ForEach-Object { "line $($_.Extent.StartLineNumber): $($_.Message)" }) -join '; ')
    $ps7 = $ast.FindAll({ param($n)
        $n -is [System.Management.Automation.Language.TernaryExpressionAst] -or
        $n -is [System.Management.Automation.Language.PipelineChainAst] -or
        ($n -is [System.Management.Automation.Language.BinaryExpressionAst] -and $n.Operator -eq 'QuestionQuestion') -or
        ($n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Operator -eq 'QuestionQuestionEquals')
    }, $true)
    Check "ps5.1 syntax $rel" ($ps7.Count -eq 0) (($ps7 | ForEach-Object { "line $($_.Extent.StartLineNumber): $($_.Extent.Text)" }) -join '; ')
}

# 2. LoadOrder lists files that exist, and every tab file is listed.
$order = @(& (Join-Path $src 'LoadOrder.ps1'))
foreach ($rel in $order) { Check "load order: $rel exists" (Test-Path -LiteralPath (Join-Path $src ($rel -replace '\\', '/'))) }
foreach ($t in Get-ChildItem (Join-Path $src 'tabs') -Filter *.ps1) { Check "load order lists tabs\$($t.Name)" ($order -contains "tabs\$($t.Name)") }

# 3. Pure helpers (src/lib/Validation.ps1, Sponsors.ps1).
. (Join-Path $src 'lib/Validation.ps1')
. (Join-Path $src 'lib/Sponsors.ps1')
foreach ($n in 'PC-01', 'A', 'abc123') { Check "Test-ComputerName '$n' valid" (Test-ComputerName $n) }
foreach ($n in '', '-PC', 'PC-', '12345', 'ABCDEFGHIJKLMNOP', 'PC_01') { Check "Test-ComputerName '$n' invalid" (-not (Test-ComputerName $n)) }
Check 'ConvertTo-PhotographerPassword' ((ConvertTo-PhotographerPassword 'Sun Flower 42!') -eq 'sunflower')
Check 'ConvertTo-SiteUsername' ((ConvertTo-SiteUsername 'Jane' "O'Neil") -eq 'joneil')
Check 'ConvertTo-SiteUsername blank last' ((ConvertTo-SiteUsername 'Jane' '') -eq '')
$csv = "Sponsor,DeployID`n Zeta ,2`nAlpha,1`nNoId,"
$sp = @(Get-Sponsors -Path (Join-Path $root 'no-such.csv') -EmbeddedCsv $csv)
Check 'Get-Sponsors embedded fallback, sorted, trimmed, skips blanks' ($sp.Count -eq 2 -and $sp[0].Sponsor -eq 'Alpha' -and $sp[1].Sponsor -eq 'Zeta')

# Release check version compare (src/lib/Release.ps1).
. (Join-Path $src 'lib/Release.ps1')
$rel = [ordered]@{ 'v3.0.2|3.0.1.5' = $true; 'v3.0.1|3.0.1.5' = $false; 'v3.0.1|3.0.1.0' = $false; 'v3.1|3.0.9.9' = $true; 'v2.9.9|3.0.0.0' = $false; 'beta|3.0.0.0' = $false }
foreach ($k in $rel.Keys) { $a = $k -split '\|'; Check "Test-NewerRelease $($a[0]) vs $($a[1]) -> $($rel[$k])" ((Test-NewerRelease $a[0] $a[1]) -eq $rel[$k]) }

# Site users status (src/lib/Status.ps1): 0 users is OK only when every installed protocol is SSO.
. (Join-Path $src 'lib/Status.ps1')
$sso = [pscustomobject]@{ SSO = $true }; $local = [pscustomobject]@{ SSO = $false }
Check 'Get-SiteUsersState 0 users, SSO only -> Good' ((Get-SiteUsersState 0 @($sso)) -eq 'Good')
Check 'Get-SiteUsersState 0 users, non-SSO -> Warn' ((Get-SiteUsersState 0 @($local)) -eq 'Warn')
Check 'Get-SiteUsersState 0 users, mixed -> Warn' ((Get-SiteUsersState 0 @($sso, $local)) -eq 'Warn')
Check 'Get-SiteUsersState 0 users, none -> Warn' ((Get-SiteUsersState 0 @()) -eq 'Warn')
Check 'Get-SiteUsersState 0 users, $null protocols -> Warn' ((Get-SiteUsersState 0 $null) -eq 'Warn')
Check 'Get-SiteUsersState 2 users, non-SSO -> Good' ((Get-SiteUsersState 2 @($local)) -eq 'Good')

# 4. Get-ResponseCode lives in a tab file (which needs WinForms), so lift just that function out via the AST.
$capAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $src 'tabs/Capture.ps1'), [ref]$null, [ref]$null)
$fn = $capAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-ResponseCode' }, $true)
Invoke-Expression $fn.Extent.Text
$cases = [ordered]@{ '00000001' = '10000000'; 'abcdef12' = '21FEDCBA'; '1234567' = '--------'; 'ZZZZZZZZ' = '--------' }
foreach ($k in $cases.Keys) { $got = Get-ResponseCode $k; Check "Get-ResponseCode '$k' -> $($cases[$k])" ($got -eq $cases[$k]) "got $got" }

$appFunctions = @(Get-ChildItem $src -Recurse -Filter *.ps1 | ForEach-Object {
    [System.Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$null, [ref]$null).FindAll(
        { param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object Name })

# 5. The build's inlining step (Build-Toolkit-Exe.ps1 without PS2EXE): markers found, result parses.
$entry = Get-Content -LiteralPath (Join-Path $root 'Install-Toolkit.ps1') -Raw
$b = $entry.IndexOf('# __SOURCES_BEGIN__'); $e = $entry.IndexOf('# __SOURCES_END__')
Check 'build markers present' ($b -ge 0 -and $e -gt $b)
Check 'embedded CSV marker present' ($entry.Contains('$EmbeddedCsv = $null # __EMBEDDED_CSV__'))
$inlined = ($order | ForEach-Object { Get-Content -LiteralPath (Join-Path $src ($_ -replace '\\', '/')) -Raw }) -join "`r`n"
$single = $entry.Substring(0, $b) + $inlined + $entry.Substring($e + '# __SOURCES_END__'.Length)
$errs = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($single, [ref]$null, [ref]$errs)
Check 'inlined single-file script parses' ($errs.Count -eq 0) (($errs | Select-Object -First 3 | ForEach-Object Message) -join '; ')

# Same for the standalone profile editor (Profile-Editor.ps1 + ProfileEditorLoadOrder.ps1).
$edOrder = @(& (Join-Path $src 'ProfileEditorLoadOrder.ps1'))
foreach ($rel in $edOrder) { Check "editor load order: $rel is in LoadOrder" ($order -contains $rel) }
$edEntry = Get-Content -LiteralPath (Join-Path $root 'Profile-Editor.ps1') -Raw
$b = $edEntry.IndexOf('# __SOURCES_BEGIN__'); $e = $edEntry.IndexOf('# __SOURCES_END__')
Check 'editor build markers present' ($b -ge 0 -and $e -gt $b -and $edEntry.Contains('$EmbeddedCsv = $null # __EMBEDDED_CSV__'))
$edInlined = ($edOrder | ForEach-Object { Get-Content -LiteralPath (Join-Path $src ($_ -replace '\\', '/')) -Raw }) -join "`r`n"
$edSingle = $edEntry.Substring(0, $b) + $edInlined + $edEntry.Substring($e + '# __SOURCES_END__'.Length)
$errs = $null; $edAst = [System.Management.Automation.Language.Parser]::ParseInput($edSingle, [ref]$null, [ref]$errs)
Check 'inlined profile editor parses' ($errs.Count -eq 0) (($errs | Select-Object -First 3 | ForEach-Object Message) -join '; ')
# Every toolkit function the editor's own code calls is in its files, so it doesn't lean on a toolkit page.
$edDefined = @($edAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object Name)
$edOwn = foreach ($f in 'Profile-Editor.ps1', 'src/ui/ProfileEditor.ps1') { [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root $f), [ref]$null, [ref]$null) }
$edCalls = @($edOwn | ForEach-Object { $_.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) } |
    ForEach-Object { $_.GetCommandName() } | Where-Object { $_ -match '^[A-Z][a-z]+-[A-Z]' } | Sort-Object -Unique)
$missing = @($edCalls | Where-Object { $edDefined -notcontains $_ -and $appFunctions -contains $_ })
Check 'profile editor defines every toolkit function it calls' ($missing.Count -eq 0) ($missing -join ', ')

# 6. Every variable the app reads is assigned somewhere, so a misspelled control name fails here instead of being $null at runtime.
# Scope is ignored (all src files share one script scope), so this catches typos, not use-before-assign.
$appFiles = @('Install-Toolkit.ps1') + @($order | ForEach-Object { 'src/' + ($_ -replace '\\', '/') })
$asts = [ordered]@{}
foreach ($rel in $appFiles) { $asts[$rel] = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root $rel), [ref]$null, [ref]$null) }
$isVar = { param($n) $n -is [System.Management.Automation.Language.VariableExpressionAst] }
function Get-VarName($v) { $v.VariablePath.UserPath -replace '^(script|global|local|private):', '' }
$assigned = @{}
foreach ($a in $asts.Values) {
    foreach ($n in $a.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] }, $true)) {
        $targets = if ($n.Left -is [System.Management.Automation.Language.ArrayLiteralAst]) { $n.Left.Elements } else { @($n.Left) }
        foreach ($t in $targets) {
            while ($t -is [System.Management.Automation.Language.AttributedExpressionAst]) { $t = $t.Child }   # [int]$x = ...
            if (& $isVar $t) { $assigned[(Get-VarName $t)] = $true }
        }
    }
    foreach ($n in $a.FindAll({ param($n) $n -is [System.Management.Automation.Language.ParameterAst] }, $true)) { $assigned[(Get-VarName $n.Name)] = $true }
    foreach ($n in $a.FindAll({ param($n) $n -is [System.Management.Automation.Language.ForEachStatementAst] }, $true)) { $assigned[(Get-VarName $n.Variable)] = $true }
}
$automatic = '_', 'args', 'Error', 'ErrorActionPreference', 'false', 'foreach', 'HOME', 'input', 'LASTEXITCODE', 'Matches', 'MyInvocation',
    'null', 'PSBoundParameters', 'PSCommandPath', 'PSItem', 'PSScriptRoot', 'PSVersionTable', 'switch', 'this', 'true'
$unknown = foreach ($rel in $asts.Keys) {
    foreach ($v in $asts[$rel].FindAll($isVar, $true)) {
        $p = $v.VariablePath
        if ($p.IsDriveQualified -and $p.DriveName -notin 'script', 'global', 'local', 'private') { continue }   # $env:X
        $name = Get-VarName $v
        if (-not $assigned.ContainsKey($name) -and $automatic -notcontains $name) { "`$$name ($rel line $($v.Extent.StartLineNumber))" }
    }
}
Check 'every variable read is assigned somewhere' (@($unknown).Count -eq 0) (($unknown | Select-Object -First 10) -join '; ')

# 7. PSScriptAnalyzer: commands and parameters Windows PowerShell 5.1 lacks. Skipped where the module isn't installed.
if ($Quick) {
    Write-Host 'SKIP PSScriptAnalyzer (-Quick)'
} elseif (Get-Module -ListAvailable PSScriptAnalyzer) {
    $settings = Join-Path $root 'PSScriptAnalyzerSettings.psd1'
    foreach ($path in @((Join-Path $root 'Install-Toolkit.ps1'), $src)) {
        foreach ($d in @(Invoke-ScriptAnalyzer -Path $path -Recurse -Settings $settings)) {
            Check "5.1 compatible $($d.ScriptName):$($d.Line)" $false $d.Message
        }
    }
    Check 'PSScriptAnalyzer ran' $true
} else {
    Write-Host 'SKIP PSScriptAnalyzer (not installed)'
}

Write-Host ''
if ($fail) { Write-Host "$fail check(s) failed"; exit 1 } else { Write-Host 'All checks passed' }
