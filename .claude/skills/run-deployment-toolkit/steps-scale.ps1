# Layout at a simulated display scale: run the driver with DEPLOYTOOLKIT_UI_SCALE set (screenshots.yml uses 1.5).
# One shot per page in light and dark, then the profile editor, and a failure listing any controls that spill out of their parent.
Write-Host "UI scale $script:UiScale (screen $script:ScreenScale, fonts x$script:FontScale)"
$tag = 'x{0}' -f [int]($script:UiScale * 100)

# Controls whose right or bottom edge passes their parent's, so they are cut off. Hidden ones are skipped.
function Get-Spills($Parent) {
    foreach ($c in @($Parent.Controls)) {
        if (-not $c.Visible) { continue }
        $w = $Parent.ClientSize.Width; $h = $Parent.ClientSize.Height
        # The TabControl is placed past its panel on purpose, to cut off its strip (Shell.ps1).
        if ($c -ne $tabs -and ($c.Right -gt $w + 1 -or $c.Bottom -gt $h + 1)) {
            '{0} "{1}" in {2} "{3}": right {4}/{5}, bottom {6}/{7}' -f $c.GetType().Name, $c.Text, $Parent.GetType().Name, $Parent.Text, $c.Right, $w, $c.Bottom, $h
        }
        if ($c -isnot [System.Windows.Forms.ListView] -and $c -isnot [System.Windows.Forms.ComboBox]) { Get-Spills $c }
    }
}

Wait-Tasks
$spills = @()
foreach ($dark in $false, $true) {
    $chkDark.Checked = $dark
    Wait-UI 300
    foreach ($page in @($tabs.TabPages)) {
        Select-Tab $page.Text
        $name = ($page.Text -replace '\W', '-').ToLower()
        if ($dark) { $name += '-dark' }
        Save-Shot "$tag-$name"
        # Per page: the other pages' controls count as hidden.
        if (-not $dark) { $spills += @(Get-Spills $form) }
    }
}
$chkDark.Checked = $false

$dlg = New-ProfileEditor $null
$pe = $script:pe
$pe.Code.Text = 'abc123'; $pe.Site.Text = '045'
Add-ProfileInstallers @('Example Study (v6.1.0) Part 1', 'Example Study (v6.1.0) Part 2') $false ''
$dlg.Show($form)
Wait-UI 500
$spills += @(Get-Spills $dlg)
Wait-UI 200
$script:shot++
$bmp = New-Object System.Drawing.Bitmap($dlg.Width, $dlg.Height)
$dlg.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle(0, 0, $dlg.Width, $dlg.Height)))
$bmp.Save((Join-Path $OutDir ('{0:D2}-{1}-profile-editor.png' -f $script:shot, $tag)), [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
$dlg.Close()

Write-Host "window $($form.ClientSize), page area $($tabs.SelectedTab.ClientSize)"
$spills = @($spills | Select-Object -Unique)
if ($spills.Count) {
    $spills | ForEach-Object { Write-Host "  $_" }
    throw "SPILL $($spills.Count) control(s) past their parent (screen $([System.Windows.Forms.Screen]::PrimaryScreen.Bounds.Size); a small one cuts the windows down)"
}
Write-Host 'No control spills past its parent.'
