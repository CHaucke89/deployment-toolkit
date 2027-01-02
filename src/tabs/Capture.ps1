$tabUsb = New-Page 'Capture' 0xE722

$grpInstallers = New-Section $tabUsb 'Installers' 14 342

$btnScan   = New-Button $grpInstallers 'Scan USB' 0 24 110
$btnBrowse = New-Button $grpInstallers 'Browse...' 118 24 110

$usbInfo = New-Label $grpInstallers 'Click Scan USB to look for setup.exe, or Browse... to pick it.' 240 21 '' 378 36 -Ellipsis

$list = New-ListBox $grpInstallers 0 62 $script:PageWidth 238
$list.HorizontalScrollbar = $true
$list.DisplayMember = 'Display'
$list.DrawMode      = 'OwnerDrawFixed'
$list.ItemHeight    = Get-Scaled 22

$legendInstalled = New-Label $grpInstallers '' 0 314
Set-StatusLabel $legendInstalled 'Installed on this computer' 'Good'
[void](New-Label $grpInstallers "$script:Dot  Not installed" 200 314 'Dim')

$btnUsb = New-Button $grpInstallers 'Install Selected' 486 308 -Primary
$btnUsb.Enabled = $false

$grpResponse = New-Section $tabUsb 'Response code' 370 62

[void](New-Label $grpResponse 'Request code' 0 30 'Dim')
$txtRequest = New-TextBox $grpResponse 90 27 90 -Mono
$txtRequest.MaxLength = 8
$txtRequest.CharacterCasing = 'Upper'

[void](New-Label $grpResponse 'Response code' 200 30 'Dim')
$txtResponse = New-TextBox $grpResponse 296 27 90 -Mono
$txtResponse.ReadOnly = $true

$lblAutoFill = New-Label $grpResponse '' 406 30 '' 212 -Ellipsis

# Copies the trainer login again, in case the copy after an install failed or was overwritten.
$grpTrainer = New-Section $tabUsb 'Trainer login' 444 62
$btnCopyTrainer = New-Button $grpTrainer 'Copy Trainer Login' 0 24 150
$btnSignInTrainer = New-Button $grpTrainer 'Sign In as Trainer' 158 24 150
$lblTrainer = New-Label $grpTrainer '' 320 21 '' 298 36 -Ellipsis

$script:usbScanned = $false

# Marks installed entries (shown in green, with "Installed") by the folder they were installed from, since study builds can share a version.
# Versions installed without a recorded source fall back to matching by version.
function Update-InstalledMarks {
    $entries = @(Get-CaptureUninstallEntries)
    $sources = @(Get-CaptureSourceFolders $entries)
    $withSource = @($entries | Where-Object { $_.Source } | ForEach-Object { $_.Name })
    $versionOnly = @(Get-CaptureInstalls | Where-Object { $withSource -notcontains $_.Name } |
        ForEach-Object { $_.Name -replace '^Capture ', '' })
    foreach ($item in $list.Items) {
        $leaf = Split-Path -Leaf $item.Folder.TrimEnd('\')
        $item.Installed = [bool](($sources -contains $leaf) -or ($item.Version -and ($versionOnly -contains $item.Version)))
    }
    $list.Invalidate()
}

# Sets every entry's text, lines the details up in a column right of the longest label, and sizes the horizontal scrollbar.
$script:detailLeft = 0
$script:InstalledPrefix = 'Installed  -  '
function Update-InstallerLabels {
    $labels = @(Get-InstallerLabels @($list.Items | ForEach-Object { $_.Folder }))
    $labelWidth = 0
    $detailWidth = 0
    for ($i = 0; $i -lt $labels.Count; $i++) {
        $list.Items[$i].Display = $labels[$i].Label
        $list.Items[$i].Detail  = $labels[$i].Detail
        $labelWidth  = [math]::Max($labelWidth, [System.Windows.Forms.TextRenderer]::MeasureText($labels[$i].Label, $list.Font).Width)
        $detailWidth = [math]::Max($detailWidth, [System.Windows.Forms.TextRenderer]::MeasureText($labels[$i].Detail, $list.Font).Width)
    }
    $script:detailLeft = $labelWidth + (Get-Scaled 16)
    $prefixWidth = [System.Windows.Forms.TextRenderer]::MeasureText($script:InstalledPrefix, $list.Font).Width
    $list.HorizontalExtent = $script:detailLeft + $prefixWidth + $detailWidth + (Get-Scaled 12)
    $list.Invalidate()
}

$list.Add_DrawItem({
    param($sender, $e)
    if ($e.Index -lt 0) { return }
    $t = $script:Theme
    $item = $list.Items[$e.Index]
    $selected = ($e.State -band [System.Windows.Forms.DrawItemState]::Selected) -ne 0
    $back = New-Brush $(if ($selected) { $t.Accent } else { $t.Input })
    $e.Graphics.FillRectangle($back, $e.Bounds)
    $back.Dispose()
    $color = if ($selected) { $t.AccentText }
        elseif ($item.Installed) { $t.Good }
        else { $t.Text }
    $flags = [System.Windows.Forms.TextFormatFlags]'Left, VerticalCenter, NoPrefix'
    $bounds = New-Object System.Drawing.Rectangle(($e.Bounds.X + (Get-Scaled 6)), $e.Bounds.Y, [math]::Max($e.Bounds.Width, $list.HorizontalExtent), $e.Bounds.Height)
    [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $item.Display, $e.Font, $bounds, $color, $flags)
    $bounds.X += $script:detailLeft
    $dim = if ($selected) { $t.AccentDim } else { $t.Dim }
    $detail = if ($item.Installed) { $script:InstalledPrefix + $item.Detail } else { $item.Detail }
    [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $detail, $e.Font, $bounds, $dim, $flags)
    $e.DrawFocusRectangle()
})
function Invoke-UsbScan {
    $script:usbScanned = $true
    $list.Items.Clear()
    $btnUsb.Enabled = $false

    Enter-Busy "Looking for USB drives..." $true
    $roots = Get-UsbDriveRoots
    if ($roots.Count -eq 0) {
        Exit-Busy
        Set-StatusLabel $usbInfo 'No USB drive detected. Insert one and click Scan USB, or click Browse...' ''
        return
    }

    $skipNames = @('$RECYCLE.BIN', 'System Volume Information')
    $found = New-Object System.Collections.Generic.List[string]
    $stack = New-Object System.Collections.Generic.Stack[string]
    foreach ($r in $roots) { $stack.Push($r) }

    $scanned = 0
    while ($stack.Count -gt 0 -and -not $script:cancelRequested) {
        $dir = $stack.Pop()
        $scanned++
        if ($scanned % 25 -eq 0) { Set-Status ("Searching USB drive for Capture installers...`n{0}" -f $dir) }
        else { [System.Windows.Forms.Application]::DoEvents() }
        try {
            if ([System.IO.File]::Exists((Join-Path $dir 'setup.exe'))) { $found.Add($dir) }
            foreach ($sub in [System.IO.Directory]::EnumerateDirectories($dir)) {
                if ($skipNames -contains (Split-Path -Leaf $sub)) { continue }
                # don't follow junctions/symlinks (avoids loops)
                if ([System.IO.File]::GetAttributes($sub) -band [System.IO.FileAttributes]::ReparsePoint) { continue }
                $stack.Push($sub)
            }
        } catch { }   # unreadable folder: skip
    }
    $cancelled = $script:cancelRequested
    Exit-Busy

    if ($cancelled) { Set-StatusLabel $usbInfo 'Scan cancelled.' ''; return }
    if ($found.Count -eq 0) { Set-StatusLabel $usbInfo 'No installer found on the USB drive. Click Browse... to pick one.' ''; return }

    foreach ($f in ($found | Sort-Object)) { [void](Add-InstallerItem $f) }
    Update-InstalledMarks
    $noun = if ($found.Count -eq 1) { 'installer' } else { 'installers' }
    Set-StatusLabel $usbInfo ('Found {0} {1}. Select one:' -f $found.Count, $noun) ''
}

# Adds an installer folder (one containing setup.exe) to the list unless it is already there; returns its item.
function Add-InstallerItem([string]$Folder) {
    foreach ($item in $list.Items) { if ($item.Folder -eq $Folder) { return $item } }
    $item = [pscustomobject]@{ Display = (Get-InstallerLabels $Folder).Label; Detail = ''; Folder = $Folder; Version = (Get-InstallerVersion $Folder); Installed = $false }
    [void]$list.Items.Add($item)
    Update-InstallerLabels
    return $item
}

# Manual fallback: pick a setup.exe anywhere (network share, local folder, unlisted drive) and add it to the list.
$btnBrowse.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title  = 'Select the Capture installer (setup.exe)'
    $dlg.Filter = 'Capture installer (setup.exe)|setup.exe|Programs (*.exe)|*.exe'
    if ($dlg.ShowDialog($form) -ne [System.Windows.Forms.DialogResult]::OK) { return }
    if ((Split-Path -Leaf $dlg.FileName) -ne 'setup.exe') {
        Show-Message "Select the installer's setup.exe." 'Warning'
        return
    }
    $item = Add-InstallerItem (Split-Path -Parent $dlg.FileName)
    Update-InstalledMarks
    $list.SelectedItem = $item
    Set-StatusLabel $usbInfo ('Added {0}. Click Install Selected to install it.' -f $item.Folder) ''
})

# While an install runs, scanning or browsing would replace the list under it, so those buttons wait too.
$script:captureBusy = $false
function Set-CaptureBusy([bool]$Busy) {
    $script:captureBusy = $Busy
    $btnScan.Enabled = -not $Busy
    $btnBrowse.Enabled = -not $Busy
    $btnUsb.Enabled = (-not $Busy) -and ($null -ne $list.SelectedItem)
}

# Cleanup and Set Site IDs open and change Capture's files, so they wait for an install or sign-in to finish.
function Test-CaptureInstallIdle {
    if ($script:captureBusy) { $what = 'install' }
    elseif (Test-TaskRunning $script:signInTask) { $what = 'sign-in' }
    else { return $true }
    Show-Message "Wait for the Capture $what to finish first." 'Warning'
    return $false
}

$btnScan.Add_Click({ Invoke-UsbScan })
$list.Add_SelectedIndexChanged({ $btnUsb.Enabled = (-not $script:captureBusy) -and ($null -ne $list.SelectedItem) })
$tabs.Add_SelectedIndexChanged({
    if ($tabs.SelectedTab -eq $tabUsb -and -not $script:usbScanned -and -not $script:captureBusy) { Invoke-UsbScan }
})

# Copies the trainer login for Capture's first sign-in. Returns it, or $null when the clipboard is busy.
function Copy-TrainerLogin {
    $login = Get-TrainerLogin
    try {
        [System.Windows.Forms.Clipboard]::SetText($login)
        Write-Log "Copied $login to the clipboard"
        return $login
    } catch {
        Write-Log "Could not copy $login to the clipboard: $($_.Exception.Message)" 'WARN'
        return $null
    }
}

$btnCopyTrainer.Add_Click({
    $login = Copy-TrainerLogin
    if ($login) { Set-StatusLabel $lblTrainer "$login copied to the clipboard." 'Good' }
    else { Set-StatusLabel $lblTrainer 'Could not copy to the clipboard. Try again.' 'Bad' }
})

# Opens Capture ($Install, else $Version's install, else the newest) and fills in the trainer login
# (lib\CaptureSignIn.ps1). -Quiet logs a failure without a message box.
function Start-CaptureSignIn([string]$Version, $Install, [switch]$Quiet) {
    if (Test-TaskRunning $script:signInTask) { return }
    if (-not $Install) { $Install = Select-CaptureInstall @(Get-CaptureInstalls) $Version }
    if (-not $Install) {
        Set-StatusLabel $lblTrainer 'Capture is not installed.' 'Bad'
        return
    }
    $login = Get-TrainerLogin
    [void](Copy-TrainerLogin)
    $btnSignInTrainer.Enabled = $false
    Set-StatusLabel $lblTrainer "Opening $($Install.Display)..." ''
    Write-Log "Opening $($Install.Exe) to sign in as $login"
    $script:signInTask = Start-BackgroundTask -ArgumentList $Install.Exe, $login -State @{ Quiet = [bool]$Quiet } `
        -Functions 'Invoke-CaptureSignInIsolated', 'New-CaptureSignInScript', 'Invoke-CaptureSignIn', 'Get-CaptureProcess', 'Find-AutomationElement' -Work {
        param($State, $Exe, $Login)
        Invoke-CaptureSignInIsolated $Exe $Login $State
    } -OnDone {
        param($Task)
        $btnSignInTrainer.Enabled = $true
        $why = $Task.Error
        if (-not $why) { $why = $Task.State.LastError }
        if ($Task.State.Outcome -eq 'Filled') {
            Set-StatusLabel $lblTrainer 'Trainer login filled in. Type the password in Capture.' 'Good'
            Write-Log 'Filled in the trainer login in Capture'
            return
        }
        if ($Task.State.Outcome -eq 'Closed') {
            Set-StatusLabel $lblTrainer 'Capture was closed before the login was filled in.' 'Warn'
            Write-Log 'Capture was closed before the trainer login was filled in'
            return
        }
        if (-not $why) { $why = "Capture's sign-in page did not appear." }
        Set-StatusLabel $lblTrainer 'Could not fill in the login. Paste it with Ctrl+V.' 'Warn'
        if ($Task.State.Quiet) { Write-Log "Could not fill in the trainer login: $why" 'WARN'; return }
        Show-Message "Could not fill in the trainer login: $why`nIt is on the clipboard: paste it into Capture with Ctrl+V." 'Warning'
    }
}

$btnSignInTrainer.Add_Click({ Start-CaptureSignIn })

function Format-TrainerCopied([string]$Login) {
    if (-not $Login) { return '' }
    return "`n`n$Login is copied to the clipboard for signing in to Capture."
}

$btnUsb.Add_Click({
    $choice = $list.SelectedItem
    if ($null -eq $choice) { return }
    $setup  = Join-Path $choice.Folder 'setup.exe'

    if (-not (Test-Path -LiteralPath $setup)) {
        Show-Message "Installer is no longer available:`n$setup`nWas the USB drive or network share removed?" 'Error'
        return
    }
    $installed = @(Get-CaptureInstalls)
    if ($installed.Count -gt 0) {
        $names = ($installed | ForEach-Object { $_.Display }) -join ', '
        if (-not (Confirm-Message "Capture is already installed ($names).`nInstall '$(Split-Path -Leaf $choice.Folder)' as well?")) { return }
    }
    if (-not (Test-InstallerFree)) { return }

    Set-CaptureBusy $true
    Write-Log "Running: $setup $SilentArgs"
    # Normal window style: if an installer ignores the switches and shows UI, the user can see it.
    [void](Start-BackgroundTask -Name 'Capture install' -Installer -Functions 'Invoke-Program' `
        -ArgumentList $setup, $SilentArgs, $choice.Folder -State @{ Folder = $choice.Folder } -Work {
        param($State, $Setup, $Arguments, $Folder)
        $State.Code = Invoke-Program $Setup $Arguments $Folder 'Normal'
    } -OnTick {
        param($Task)
        Set-StatusLabel $usbInfo ("Installing '{0}' silently... {1:mm\:ss}" -f (Split-Path -Leaf $Task.State.Folder), $Task.Watch.Elapsed) ''
    } -OnDone {
        param($Task)
        $folder = $Task.State.Folder
        $name = Split-Path -Leaf $folder
        Set-CaptureBusy $false
        Update-InstalledMarks
        if ($Task.Error) {
            Set-StatusLabel $usbInfo "Could not run the installer for '$name'." 'Bad'
            Show-Message "Could not run the installer:`n$($Task.Error)" 'Error'
            return
        }
        $code = $Task.State.Code
        Write-Log ('Finished: Capture install from {0} (exit code {1}, {2:mm\:ss})' -f $folder, $code, $Task.Watch.Elapsed)
        $r = Get-ExitResult $code
        if (-not $r.Ok) {
            Set-StatusLabel $usbInfo "The installer for '$name' exited with code $code." 'Bad'
            Show-Message "The installer exited with code $code.`nIf nothing was installed, run setup.exe from $folder manually." 'Warning'
            return
        }
        $login = Copy-TrainerLogin
        $copied = if ($login) { ' Trainer login copied.' } else { '' }
        if ($r.Restart) {
            Set-StatusLabel $usbInfo "Installed '$name'. Restart to finish.$copied" 'Warn'
            Show-Message "Capture is installed. Restart to finish.$(Format-TrainerCopied $login)" 'Information'
        } else {
            Set-StatusLabel $usbInfo "Installed '$name'.$copied" 'Good'
            Write-Log "Installation completed successfully: $name"
            if (Confirm-Message "Capture is installed.$(Format-TrainerCopied $login)`n`nOpen Capture and fill in the trainer login now?" 'Information') {
                Start-CaptureSignIn (Get-InstallerVersion $folder)
            }
        }
    })
})

# Placeholder: the real calculation is left out of the public copy. Returns the request code reversed.
function Get-ResponseCode([string]$request) {
    $value = [uint32]0
    if ($request.Length -ne 8 -or
        -not [uint32]::TryParse($request, 'HexNumber', [System.Globalization.CultureInfo]::InvariantCulture, [ref]$value)) {
        return '--------'
    }
    return -join ($request.ToUpper().ToCharArray()[7..0])
}

$txtRequest.Add_TextChanged({ $txtResponse.Text = Get-ResponseCode $txtRequest.Text.Trim() })

# Capture connects to the named pipe "CapturePipe", writes the request code as one line and reads the response back as one.
# The toolkit runs elevated, so without an explicit DACL the non-elevated Capture process can't open the pipe for writing.
$script:rcgShared = [hashtable]::Synchronized(@{ Stop = $false; State = 'Starting'; Request = $null; Seq = 0 })
$rcgListener = {
    param($shared, [string]$computeText)
    $compute = [scriptblock]::Create($computeText)
    while (-not $shared.Stop) {
        $pipe = $null
        try {
            $sec = New-Object System.IO.Pipes.PipeSecurity
            $users = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-11')   # Authenticated Users
            # CreateNewInstance is included because a client opening with GENERIC_WRITE asks for it.
            $sec.AddAccessRule((New-Object System.IO.Pipes.PipeAccessRule($users,
                [System.IO.Pipes.PipeAccessRights]'ReadWrite, CreateNewInstance, Synchronize', 'Allow')))
            foreach ($sid in 'S-1-5-32-544', 'S-1-5-18') {   # Administrators, SYSTEM
                $sec.AddAccessRule((New-Object System.IO.Pipes.PipeAccessRule(
                    (New-Object System.Security.Principal.SecurityIdentifier($sid)), 'FullControl', 'Allow')))
            }
            $pipe = New-Object System.IO.Pipes.NamedPipeServerStream('CapturePipe', 'InOut', 1, 'Byte',
                'Asynchronous', 0, 0, $sec)
            $shared.State = 'Listening'
            $wait = $pipe.BeginWaitForConnection($null, $null)
            while (-not $wait.AsyncWaitHandle.WaitOne(500)) { if ($shared.Stop) { return } }
            $pipe.EndWaitForConnection($wait)

            $reader = New-Object System.IO.StreamReader($pipe)
            $writer = New-Object System.IO.StreamWriter($pipe)
            $writer.AutoFlush = $true
            $request = $reader.ReadLine()
            $writer.WriteLine((& $compute $request))
            $pipe.WaitForPipeDrain()
            $shared.Request = $request
            $shared.Seq++
        } catch {
            # Most likely ResponseCodeGenerator.exe (or a second toolkit) already owns the pipe.
            $shared.State = 'Off: ' + $_.Exception.Message
            Start-Sleep -Seconds 3
        } finally {
            if ($pipe) { $pipe.Dispose() }
        }
    }
}
$rcgPs = [PowerShell]::Create()
[void]$rcgPs.AddScript($rcgListener).AddArgument($script:rcgShared).AddArgument(${function:Get-ResponseCode}.ToString())
[void]$rcgPs.BeginInvoke()

# Shows the listener's state when it changes and copies a request Capture sent into the boxes (UI thread).
$script:rcgSeenSeq = 0
$script:rcgShownState = $null
$rcgTimer = New-Object System.Windows.Forms.Timer
$rcgTimer.Interval = 500
$rcgTimer.Add_Tick({
    $state = $script:rcgShared.State
    if ($state -ne $script:rcgShownState) {
        $script:rcgShownState = $state
        if ($state -eq 'Listening') { Set-StatusLabel $lblAutoFill 'Auto-fill ready' 'Good' }
        else                        { Set-StatusLabel $lblAutoFill $state 'Warn' }
        $script:LabelTip.SetToolTip($lblAutoFill, $state)
    }
    if ($script:rcgShared.Seq -ne $script:rcgSeenSeq) {
        $script:rcgSeenSeq = $script:rcgShared.Seq
        $txtRequest.Text = $script:rcgShared.Request
        Write-Log "Response code sent to Capture for request code $($script:rcgShared.Request)"
    }
})
$rcgTimer.Start()
$form.Add_FormClosed({ $script:rcgShared.Stop = $true; $rcgTimer.Stop() })
