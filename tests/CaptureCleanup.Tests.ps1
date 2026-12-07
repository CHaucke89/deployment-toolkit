BeforeAll {
    . (Join-Path $PSScriptRoot '../src/lib/CaptureCleanup.ps1')
}

Describe 'Get-InstallerVersion' {
    It 'reads the version from the folder name' {
        Get-InstallerVersion 'D:\Example Study (v6.1.0) Part 1' | Should -BeExactly 'v6.1.0'
        Get-InstallerVersion 'D:\Installer 3.6.0' | Should -BeExactly 'v3.6.0'
    }

    It 'falls back to the rest of the path' {
        Get-InstallerVersion 'D:\Study v5.2.1\Disk 1' | Should -BeExactly 'v5.2.1'
    }

    It 'returns $null when nothing has a version' {
        Get-InstallerVersion (Join-Path $TestDrive 'Installer') | Should -BeNullOrEmpty
    }
}

# Touches only $TestDrive.
Describe 'Remove-CaptureDataExceptProtected' {
    BeforeEach {
        $db = Join-Path $TestDrive 'Databases'
        Remove-Item -LiteralPath $db -Recurse -Force -ErrorAction SilentlyContinue
        foreach ($f in 'Registered_Users.sdf', 'site.sdf', 'Study A\1\photo.jpg', 'Study A\Registered_Users.sdf', 'Study A\study.sdf', 'Study B\2\photo.jpg') {
            $path = Join-Path $db $f
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $path) | Out-Null
            Set-Content -LiteralPath $path -Value $f
        }
        Remove-CaptureDataExceptProtected $db
    }

    It 'keeps every Registered_Users.sdf' {
        Join-Path $db 'Registered_Users.sdf' | Should -Exist
        Join-Path $db 'Study A\Registered_Users.sdf' | Should -Exist
    }

    It 'deletes everything else' {
        Join-Path $db 'site.sdf' | Should -Not -Exist
        Join-Path $db 'Study A\study.sdf' | Should -Not -Exist
        Join-Path $db 'Study A\1' | Should -Not -Exist
        Join-Path $db 'Study B' | Should -Not -Exist
    }
}

# Touches only $TestDrive.
Describe 'Copy-RegisteredUsers' {
    BeforeAll {
        function New-UsersFile([string]$Version, [string]$Text) {
            $path = Join-Path $script:CaptureDataRoot "$Version\Databases\Registered_Users.sdf"
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $path) | Out-Null
            Set-Content -LiteralPath $path -Value $Text
        }
        function Get-UsersFile([string]$Version) {
            Get-Content -LiteralPath (Join-Path $script:CaptureDataRoot "$Version\Databases\Registered_Users.sdf")
        }
    }

    BeforeEach {
        $script:CaptureDataRoot = Join-Path $TestDrive 'Data'
        Remove-Item -LiteralPath $script:CaptureDataRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'copies the first file found to the versions without one' {
        New-UsersFile 'v2' 'from v2'
        New-UsersFile 'v3' 'from v3'
        (Copy-RegisteredUsers 'v1', 'v2', 'v3', 'v4') -join ',' | Should -BeExactly 'v1,v4'
        Get-UsersFile 'v1' | Should -BeExactly 'from v2'
        Get-UsersFile 'v4' | Should -BeExactly 'from v2'
    }

    It 'never overwrites an existing file' {
        New-UsersFile 'v2' 'from v2'
        New-UsersFile 'v3' 'from v3'
        Copy-RegisteredUsers 'v2', 'v3' | Out-Null
        Get-UsersFile 'v3' | Should -BeExactly 'from v3'
    }

    It 'does nothing when no version has one' {
        @(Copy-RegisteredUsers 'v1', 'v2').Count | Should -Be 0
        Join-Path $script:CaptureDataRoot 'v1' | Should -Not -Exist
    }
}
