# Tab: Scripts (helper scripts installed as scheduled tasks)

$tabScripts = New-Page 'Scripts' 0xE943

$rowsHeight = $script:HelperScripts.Count * 38
$grpScripts = New-Section $tabScripts 'helper scripts' 14 ($rowsHeight + 52)

$scriptRows = foreach ($i in 0..($script:HelperScripts.Count - 1)) {
    $def = $script:HelperScripts[$i]
    $y = 26 + $i * 38
    $name = New-Object System.Windows.Forms.Label
    $name.Text     = $def.Name
    $name.Location = New-Object System.Drawing.Point(0, ($y + 6))
    $name.Size     = New-Object System.Drawing.Size(180, 18)
    $grpScripts.Controls.Add($name)

    $state = New-Object System.Windows.Forms.Label
    $state.Location = New-Object System.Drawing.Point(190, ($y + 6))
    $state.Size     = New-Object System.Drawing.Size(130, 18)
    $grpScripts.Controls.Add($state)

    $buttons = foreach ($b in @(@('Install', 330), @('Turn On', 429), @('Turn Off', 528))) {
        $btn = New-Button $grpScripts $b[0] $b[1] $y 90
        $btn.Tag = $def
        $btn
    }
    [pscustomobject]@{ Def = $def; State = $state; Install = $buttons[0]; On = $buttons[1]; Off = $buttons[2]; Busy = $false }
}

$scriptsNote = New-Object System.Windows.Forms.Label
Set-StatusLabel $scriptsNote 'Script files not found. Put the Scripts folder next to DeployToolkit.exe to install them.' 'Bad'
$scriptsNote.Location  = New-Object System.Drawing.Point(0, ($rowsHeight + 32))
$scriptsNote.Size      = New-Object System.Drawing.Size($script:PageWidth, 18)
$grpScripts.Controls.Add($scriptsNote)

foreach ($row in $scriptRows) {
    $row.Install.Add_Click({
        $def = $this.Tag
        $bat = Find-ScriptsFile $def.Installer
        if (-not $bat) { return }
        if (-not (Test-InstallerFree)) { return }
        $row = $scriptRows | Where-Object { $_.Def -eq $def }
        $row.Busy = $true
        foreach ($b in $row.Install, $row.On, $row.Off) { $b.Enabled = $false }
        Write-Log "Running: $bat"
        [void](Start-BackgroundTask -Name "$($def.Name) install" -Installer -Functions 'Invoke-Program' -ArgumentList $bat `
            -State @{ Row = $row } -Work {
            param($State, $Bat)
            $State.Code = Invoke-Program $Bat $null (Split-Path -Parent $Bat) 'Normal'
        } -OnTick {
            param($Task)
            Set-StatusLabel $Task.State.Row.State ('Installing... {0:mm\:ss}' -f $Task.Watch.Elapsed) ''
        } -OnDone {
            param($Task)
            $row = $Task.State.Row
            $row.Busy = $false
            Update-ScriptsTab
            if ($Task.Error) { Show-Message "Could not install $($row.Def.Name):`n$($Task.Error)" 'Error'; return }
            Write-Log ('Finished: {0} (exit code {1}, {2:mm\:ss})' -f $row.Def.Name, $Task.State.Code, $Task.Watch.Elapsed)
        })
    })
    $row.On.Add_Click({
        try { Set-HelperTaskEnabled $this.Tag.Task $true; Write-Log "Turned on $($this.Tag.Name)" }
        catch { Show-Message "Could not turn on $($this.Tag.Name):`n$($_.Exception.Message)" 'Error' }
        Update-ScriptsTab
    })
    $row.Off.Add_Click({
        try { Set-HelperTaskEnabled $this.Tag.Task $false; Write-Log "Turned off $($this.Tag.Name)" }
        catch { Show-Message "Could not turn off $($this.Tag.Name):`n$($_.Exception.Message)" 'Error' }
        Update-ScriptsTab
    })
}

function Update-ScriptsTab {
    $missing = $false
    foreach ($row in $scriptRows) {
        if ($row.Busy) { continue }
        $state = Get-HelperTaskState $row.Def.Task
        $hasBat = [bool](Find-ScriptsFile $row.Def.Installer)
        if ($state -eq 'Not installed' -and -not $hasBat) { $missing = $true }
        Set-StatusLabel $row.State $state $(if ($state -eq 'On') { 'Good' } else { 'Bad' })
        $row.Install.Enabled = ($state -eq 'Not installed') -and $hasBat
        $row.On.Enabled      = ($state -eq 'Off')
        $row.Off.Enabled     = ($state -eq 'On')
    }
    $scriptsNote.Visible = $missing
}

$tabs.Add_SelectedIndexChanged({
    if ($tabs.SelectedTab -eq $tabScripts) { Update-ScriptsTab }
})
