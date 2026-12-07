# Compatibility checks for Windows PowerShell 5.1 on Windows 10 (the target), used by smoke.ps1 and editors.
@{
    IncludeRules = @('PSUseCompatibleCommands', 'PSUseCompatibleSyntax')
    Rules        = @{
        PSUseCompatibleCommands = @{
            Enable         = $true
            TargetProfiles = @('win-48_x64_10.0.17763.0_5.1.17763.316_x64_4.0.30319.42000_framework')
            # Our own function (lib\Log.ps1); the rule mistakes it for a same-named command from another platform.
            IgnoreCommands = @('Write-Log')
        }
        PSUseCompatibleSyntax   = @{
            Enable         = $true
            TargetVersions = @('5.1')
        }
    }
}
