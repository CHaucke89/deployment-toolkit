# Shared progress window and busy/message helpers. Requires $form and $appTitle (see MainWindow.ps1).

$status = New-Object System.Windows.Forms.Form
$status.Text            = $appTitle
$status.ClientSize      = New-Object System.Drawing.Size(410, 120)
$status.StartPosition   = 'CenterParent'
$status.FormBorderStyle = 'FixedDialog'
$status.ControlBox      = $false
$status.ShowInTaskbar   = $false
$status.TopMost         = $true
$status.Font            = $script:UiFont

$statusLabel = New-Object System.Windows.Forms.Label
$statusLabel.Location = New-Object System.Drawing.Point(15, 12)
$statusLabel.Size     = New-Object System.Drawing.Size(380, 40)
$status.Controls.Add($statusLabel)

$bar = New-Object System.Windows.Forms.ProgressBar
$bar.Style    = 'Marquee'
$bar.Location = New-Object System.Drawing.Point(15, 58)
$bar.Size     = New-Object System.Drawing.Size(380, 18)
$status.Controls.Add($bar)

$script:cancelRequested = $false
$btnStop = New-Object System.Windows.Forms.Button
$btnStop.Text     = 'Cancel'
$btnStop.Location = New-Object System.Drawing.Point(320, 86)
$btnStop.Size     = New-Object System.Drawing.Size(75, 24)
$btnStop.Add_Click({ $script:cancelRequested = $true })
$status.Controls.Add($btnStop)

function Set-Status([string]$text) {
    $statusLabel.Text = $text
    [System.Windows.Forms.Application]::DoEvents()
}

function Enter-Busy([string]$text, [bool]$cancellable = $false) {
    $script:cancelRequested = $false
    $btnStop.Visible = $cancellable
    $form.Enabled = $false
    $status.Show($form)
    if ($statusBarText) { $statusBarText.Text = ($text -split "`n")[0] }
    Set-Status $text
}

function Exit-Busy {
    $status.Hide()
    if ($statusBarText) { $statusBarText.Text = 'Ready' }
    $form.Enabled = $true
    [void]$form.Activate()
}

# Every message shown is also written to the log; pass any password it contains as $Secret to mask it there.
function Show-Message([string]$text, [string]$icon, [string[]]$Secret) {
    Write-Log $text (Get-LogLevel $icon) $Secret
    [void][System.Windows.Forms.MessageBox]::Show($form, $text, $appTitle, 'OK', $icon)
}

# Yes/No question; $true when answered Yes. -DefaultNo makes No the default button.
function Confirm-Message([string]$text, [string]$icon = 'Question', [switch]$DefaultNo) {
    $default = if ($DefaultNo) { 'Button2' } else { 'Button1' }
    return [System.Windows.Forms.MessageBox]::Show($form, $text, $appTitle, 'YesNo', $icon, $default) -eq [System.Windows.Forms.DialogResult]::Yes
}

# Starts a process and keeps the UI alive with an elapsed timer until it exits.
function Invoke-WithProgress([string]$file, [string]$arguments, [string]$workDir, [string]$windowStyle, [string]$label) {
    $p = @{ FilePath = $file; PassThru = $true; WindowStyle = $windowStyle }
    if ($arguments) { $p.ArgumentList = $arguments }
    if ($workDir)   { $p.WorkingDirectory = $workDir }
    Write-Log "Running: $file $arguments"
    try { $proc = Start-Process @p }
    catch { Write-Log "Could not start ${file}: $($_.Exception.Message)" 'ERROR'; throw }
    $null = $proc.Handle   # cache handle so ExitCode is readable after exit
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while (-not $proc.HasExited) {
        Set-Status ("{0}`nElapsed: {1:mm\:ss}" -f $label, $sw.Elapsed)
        Start-Sleep -Milliseconds 250
    }
    Write-Log ("Finished: {0} (exit code {1}, {2:mm\:ss})" -f (Split-Path -Leaf $file), $proc.ExitCode, $sw.Elapsed)
    return $proc.ExitCode
}

# Small modal prompt for one line of text. Returns the trimmed text, or $null when cancelled.
function Read-Text([string]$Prompt, [string]$Default) {
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text            = $appTitle
    $dlg.ClientSize      = New-Object System.Drawing.Size(380, 120)
    $dlg.StartPosition   = 'CenterParent'
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.MaximizeBox     = $false
    $dlg.MinimizeBox     = $false
    $dlg.ShowInTaskbar   = $false
    $dlg.Font            = $script:UiFont

    [void](New-Label $dlg $Prompt 12 10 '' 356 36)
    $box = New-TextBox $dlg 12 50 356
    $box.Text = $Default

    $ok = New-Object System.Windows.Forms.Button
    $ok.Text         = 'OK'
    $ok.Location     = New-Object System.Drawing.Point(212, 84)
    $ok.Size         = New-Object System.Drawing.Size(75, 26)
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
    Set-Role $ok 'Primary'
    $dlg.Controls.Add($ok)
    $dlg.AcceptButton = $ok

    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text         = 'Cancel'
    $cancel.Location     = New-Object System.Drawing.Point(293, 84)
    $cancel.Size         = New-Object System.Drawing.Size(75, 26)
    $cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $dlg.Controls.Add($cancel)
    $dlg.CancelButton = $cancel

    Set-ControlTheme $dlg
    $result = $dlg.ShowDialog($form)
    $text = $box.Text.Trim()
    $dlg.Dispose()
    if ($result -ne [System.Windows.Forms.DialogResult]::OK) { return $null }
    return $text
}
