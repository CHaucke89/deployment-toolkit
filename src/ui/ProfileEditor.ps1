# Site profile editor: a form that writes site-profile.json, so nobody has to edit JSON (lib\SiteProfile.ps1).
# Opened from the Setup page's New Profile and Edit Profile buttons, and as its own window by Profile-Editor.ps1.

$script:ProfileNone = '(not set)'
$script:ScriptChoices = @('Leave as is', 'On', 'Off')

# Builds the editor filled from $Fields (Get-SiteProfileFields; $null for a new profile). Returns the form; its
# controls are in $script:pe. -Standalone makes it the app's main window: New and Open buttons, and Save keeps it open.
function New-ProfileEditor($Fields, [switch]$Standalone) {
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text            = "$appTitle - Site profile"
    $dlg.ClientSize      = New-Object System.Drawing.Size(600, 594)
    $dlg.StartPosition   = 'CenterParent'
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.MaximizeBox     = $false
    $dlg.MinimizeBox     = $false
    $dlg.ShowInTaskbar   = $false
    $dlg.Font            = $script:UiFont
    if ($Standalone) {
        $dlg.Text          = $appTitle
        $dlg.StartPosition = 'CenterScreen'
        $dlg.MinimizeBox   = $true
        $dlg.ShowInTaskbar = $true
        if ($isExe) { $dlg.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon($procPath) }
    }
    $pe = @{ Form = $dlg; Standalone = [bool]$Standalone }
    $script:pe = $pe
    $x = 120
    $w = 460

    # Sites have no names: the site number is the profile's Site and the middle of the computer name.
    [void](New-Label $dlg 'Site number' 20 23 'Dim')
    $pe.Site = New-TextBox $dlg $x 20 150 -Mono

    [void](New-Label $dlg 'Billing code' 20 57 'Dim')
    $pe.Code = New-TextBox $dlg $x 54 150 -Mono
    [void](New-Label $dlg 'Laptop' 286 57 'Dim')
    $pe.Laptop = New-TextBox $dlg 338 54 70 -Mono
    $pe.Laptop.Text = '1'
    $pe.NamePreview = New-Label $dlg '' $x 82
    $pe.Code.Add_TextChanged({ Update-ProfileNamePreview })
    $pe.Site.Add_TextChanged({ Update-ProfileNamePreview })
    $pe.Laptop.Add_TextChanged({ Update-ProfileNamePreview })

    [void](New-Label $dlg 'Photographer' 20 115 'Dim')
    $pe.Photo = New-TextBox $dlg $x 112 150 -Mono
    [void](New-Label $dlg 'Site Photographer password, letters only' 286 115 'Dim')

    [void](New-Label $dlg 'Time zone' 20 149 'Dim')
    $pe.TimeZone = New-Object System.Windows.Forms.ComboBox
    $pe.TimeZone.DropDownStyle = 'DropDownList'
    $pe.TimeZone.DisplayMember = 'DisplayName'
    $pe.TimeZone.Location = New-Object System.Drawing.Point($x, 146)
    $pe.TimeZone.Size     = New-Object System.Drawing.Size($w, 24)
    [void]$pe.TimeZone.Items.Add([pscustomobject]@{ Id = ''; DisplayName = $script:ProfileNone })
    foreach ($tz in @(Get-TimeZone -ListAvailable)) { [void]$pe.TimeZone.Items.Add($tz) }
    $dlg.Controls.Add($pe.TimeZone)

    [void](New-Label $dlg 'Sponsor' 20 183 'Dim')
    $pe.Sponsor = New-Object System.Windows.Forms.ComboBox
    $pe.Sponsor.DropDownStyle = 'DropDownList'
    $pe.Sponsor.Location = New-Object System.Drawing.Point($x, 180)
    $pe.Sponsor.Size     = New-Object System.Drawing.Size($w, 24)
    [void]$pe.Sponsor.Items.Add($script:ProfileNone)
    foreach ($s in $sponsors) { [void]$pe.Sponsor.Items.Add($s.Sponsor) }
    $dlg.Controls.Add($pe.Sponsor)

    [void](New-Label $dlg 'Installers' 20 217 'Dim')
    # Plain check boxes in a scrolling panel: a CheckedListBox's check marks fail to draw under the toolkit's theming.
    $pe.Installers = New-Object System.Windows.Forms.FlowLayoutPanel
    $pe.Installers.FlowDirection = 'TopDown'
    $pe.Installers.WrapContents  = $false
    $pe.Installers.AutoScroll    = $true
    $pe.Installers.BorderStyle   = 'FixedSingle'
    Set-Role $pe.Installers 'Surface'
    $pe.Installers.Location = New-Object System.Drawing.Point($x, 214)
    $pe.Installers.Size     = New-Object System.Drawing.Size(320, 78)
    $dlg.Controls.Add($pe.Installers)
    $btnScan = New-Button $dlg 'Scan USB' 448 214
    $btnAddInstaller = New-Button $dlg 'Browse...' 448 248
    $btnScan.Add_Click({
        Enter-Busy 'Searching the USB drive for Capture installers...'
        try { $names = Get-InstallerFolderNames @(Get-UsbDriveRoots) } finally { Exit-Busy; $script:pe.Form.Activate() }
        Add-ProfileInstallers $names $false 'No installer found on the USB drive.'
    })
    $btnAddInstaller.Add_Click({
        $open = New-Object System.Windows.Forms.OpenFileDialog
        $open.Title  = 'Select the Capture installer (setup.exe)'
        $open.Filter = 'Capture installer (setup.exe)|setup.exe'
        if ($open.ShowDialog($script:pe.Form) -ne [System.Windows.Forms.DialogResult]::OK) { return }
        Add-ProfileInstallers @(Split-Path -Leaf (Split-Path -Parent $open.FileName)) $true ''
    })

    [void](New-Label $dlg 'Site users' 20 305 'Dim')
    $pe.Users = New-Object System.Windows.Forms.ListView
    $pe.Users.View          = 'Details'
    $pe.Users.FullRowSelect = $true
    $pe.Users.HeaderStyle   = 'Nonclickable'
    $pe.Users.Location      = New-Object System.Drawing.Point($x, 302)
    $pe.Users.Size          = New-Object System.Drawing.Size(320, 92)
    [void]$pe.Users.Columns.Add('Name', 200)
    [void]$pe.Users.Columns.Add('Username', 100)
    $dlg.Controls.Add($pe.Users)
    $btnRemoveUser = New-Button $dlg 'Remove' 448 302
    $btnRemoveUser.Add_Click({ foreach ($item in @($script:pe.Users.SelectedItems)) { $script:pe.Users.Items.Remove($item) } })

    [void](New-Label $dlg 'Prefix' $x 400 'Dim')
    [void](New-Label $dlg 'First name' ($x + 66) 400 'Dim')
    [void](New-Label $dlg 'Last name' ($x + 194) 400 'Dim')
    $pe.Prefix = New-TextBox $dlg $x 418 60
    $pe.First  = New-TextBox $dlg ($x + 66) 418 122
    $pe.Last   = New-TextBox $dlg ($x + 194) 418 126
    $btnAddUser = New-Button $dlg 'Add User' 448 415
    $btnAddUser.Add_Click({ Add-ProfileUserFromBoxes })
    Set-EnterButton $pe.Last $btnAddUser

    [void](New-Label $dlg 'Scripts' 20 457 'Dim')
    $pe.Scripts = @{}
    $sx = $x
    foreach ($s in $script:HelperScripts) {
        [void](New-Label $dlg $s.Name $sx 454)
        $c = New-Object System.Windows.Forms.ComboBox
        $c.DropDownStyle = 'DropDownList'
        $c.Location = New-Object System.Drawing.Point($sx, 474)
        $c.Size     = New-Object System.Drawing.Size(148, 24)
        foreach ($choice in $script:ScriptChoices) { [void]$c.Items.Add($choice) }
        $c.SelectedIndex = 0
        $dlg.Controls.Add($c)
        $pe.Scripts[$s.Name] = $c
        $sx += 156
    }

    $pe.Mdm = New-Object System.Windows.Forms.CheckBox
    $pe.Mdm.Text     = 'Enroll in Resolve MDM'
    $pe.Mdm.AutoSize = $true
    $pe.Mdm.Location = New-Object System.Drawing.Point($x, 512)
    $dlg.Controls.Add($pe.Mdm)

    [void](New-Panel $dlg 'Line' 0 541 600 1)
    $pe.Save = New-Button $dlg 'Save...' 340 552 116 -Primary
    $cancel  = New-Button $dlg $(if ($Standalone) { 'Close' } else { 'Cancel' }) 464 552 116
    $cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $dlg.CancelButton = $cancel
    $pe.Save.Add_Click({ Save-ProfileEditor })
    if ($Standalone) {
        # Both close this window with Retry; Profile-Editor.ps1 then opens a fresh one on $pe.OpenPath.
        $btnNew  = New-Button $dlg 'New' 20 552 100
        $btnOpen = New-Button $dlg 'Open...' 128 552 100
        $btnNew.Add_Click({ $script:pe.OpenPath = ''; $script:pe.Form.DialogResult = [System.Windows.Forms.DialogResult]::Retry })
        $btnOpen.Add_Click({
            $open = New-Object System.Windows.Forms.OpenFileDialog
            $open.Title  = 'Open a site profile'
            $open.Filter = 'Site profile (*.json)|*.json'
            if ($open.ShowDialog($script:pe.Form) -ne [System.Windows.Forms.DialogResult]::OK) { return }
            $script:pe.OpenPath = $open.FileName
            $script:pe.Form.DialogResult = [System.Windows.Forms.DialogResult]::Retry
        })
        # Same setting as the toolkit's Dark theme box (Theme.ps1). Set-Theme restyles $form, which is this window here.
        $pe.Dark = New-Object System.Windows.Forms.CheckBox
        $pe.Dark.Text     = 'Dark theme'
        $pe.Dark.AutoSize = $true
        $pe.Dark.Location = New-Object System.Drawing.Point(240, 558)
        $pe.Dark.Checked  = $script:Theme.Dark
        $pe.Dark.TabStop  = $false
        $dlg.Controls.Add($pe.Dark)
        $pe.Dark.Add_CheckedChanged({
            $name = if ($script:pe.Dark.Checked) { 'Dark' } else { 'Light' }
            if ($name -eq $script:Theme.Name) { return }
            Set-Theme $name
            Update-ProfileNamePreview
        })
    }
    # Closing with changes not saved asks first.
    $dlg.Add_FormClosing({
        param($sender, $e)
        $pe = $script:pe
        if ($sender.DialogResult -eq [System.Windows.Forms.DialogResult]::OK) { return }
        if ((ConvertTo-SiteProfileJson (Get-ProfileEditorFields)) -eq $pe.SavedJson) { return }
        $answer = [System.Windows.Forms.MessageBox]::Show($sender, 'Close without saving your changes?', $appTitle, 'YesNo', 'Question')
        if ($answer -ne [System.Windows.Forms.DialogResult]::Yes) { $e.Cancel = $true; $sender.DialogResult = 'None' }
    })

    if ($Fields) { Set-ProfileEditorFields $Fields }
    else {
        $pe.TimeZone.SelectedIndex = 0
        $pe.Sponsor.SelectedIndex = 0
    }
    Update-ProfileNamePreview
    $pe.SavedJson = ConvertTo-SiteProfileJson (Get-ProfileEditorFields)
    Set-ControlTheme $dlg
    return $dlg
}

function Set-ProfileEditorFields($Fields) {
    $pe = $script:pe
    $pe.Site.Text = $Fields.Site
    $pe.Photo.Text = $Fields.PhotographerPassword
    $parts = Split-StudyComputerName $Fields.ComputerName
    # The computer name's site number wins over the Site field (which older profiles used for a name).
    if ($parts) { $pe.Code.Text = $parts.BillingCode; $pe.Site.Text = $parts.SiteNumber; $pe.Laptop.Text = $parts.Laptop }
    # Values the form has no place for are kept as they are, so saving doesn't drop them.
    elseif ($Fields.ComputerName) { $pe.KeptName = $Fields.ComputerName }
    $pe.TimeZone.SelectedIndex = 0
    for ($i = 1; $i -lt $pe.TimeZone.Items.Count; $i++) { if ($pe.TimeZone.Items[$i].Id -eq $Fields.TimeZone) { $pe.TimeZone.SelectedIndex = $i } }
    if ($Fields.TimeZone -and $pe.TimeZone.SelectedIndex -eq 0) {
        $pe.TimeZone.SelectedIndex = $pe.TimeZone.Items.Add([pscustomobject]@{ Id = $Fields.TimeZone; DisplayName = "$($Fields.TimeZone) (unknown)" })
    }
    $at = $pe.Sponsor.Items.IndexOf($Fields.Sponsor)
    if ($Fields.Sponsor -and $at -lt 0) { $at = $pe.Sponsor.Items.Add($Fields.Sponsor) }
    $pe.Sponsor.SelectedIndex = [math]::Max($at, 0)
    $pe.KeptScripts = [ordered]@{}
    foreach ($name in $Fields.Scripts.Keys) { if (-not $pe.Scripts.ContainsKey($name)) { $pe.KeptScripts[$name] = $Fields.Scripts[$name] } }
    Add-ProfileInstallers $Fields.Installers $true ''
    foreach ($u in $Fields.Users) { Add-ProfileUser $u.Prefix $u.First $u.Last }
    foreach ($name in $Fields.Scripts.Keys) {
        if ($pe.Scripts.ContainsKey($name)) { $pe.Scripts[$name].SelectedItem = if ($Fields.Scripts[$name]) { 'On' } else { 'Off' } }
    }
    $pe.Mdm.Checked = $Fields.ResolveMdm
}

# Adds installer folder names not listed yet; $Checked ticks them (an installer picked by hand, or one the profile has).
function Add-ProfileInstallers([string[]]$Names, [bool]$Checked, [string]$NoneText) {
    $list = $script:pe.Installers
    if (-not @($Names | Where-Object { $_ }).Count) {
        if ($NoneText) { Show-Message $NoneText 'Information' }
        return
    }
    foreach ($n in $Names) {
        $box = @($list.Controls | Where-Object { $_.Text -eq $n })[0]
        if (-not $box) {
            $box = New-Object System.Windows.Forms.CheckBox
            $box.Text = $n
            $box.AutoSize = $true
            $box.UseMnemonic = $false
            $list.Controls.Add($box)
            Set-ControlTheme $box
        }
        if ($Checked) { $box.Checked = $true }
    }
}

function Add-ProfileUser([string]$Prefix, [string]$First, [string]$Last) {
    $username = ConvertTo-SiteUsername $First $Last
    $full = (@($Prefix, $First, $Last) | Where-Object { $_ }) -join ' '
    $item = New-Object System.Windows.Forms.ListViewItem($full)
    [void]$item.SubItems.Add($username)
    $item.Tag = [pscustomobject]@{ Prefix = $Prefix; First = $First; Last = $Last }
    [void]$script:pe.Users.Items.Add($item)
}

function Add-ProfileUserFromBoxes {
    $pe = $script:pe
    $first = $pe.First.Text.Trim()
    $last = $pe.Last.Text.Trim()
    if (-not (ConvertTo-SiteUsername $first $last)) {
        Show-Message 'Enter the user''s first and last name.' 'Warning'
        return
    }
    Add-ProfileUser $pe.Prefix.Text.Trim() $first $last
    foreach ($box in $pe.Prefix, $pe.First, $pe.Last) { $box.Text = '' }
    [void]$pe.Prefix.Focus()
}

# Shows the computer name the billing code and site number make, in red when Windows wouldn't accept it.
# Without a billing code the computer keeps its name (or the profile's hand-written one).
function Update-ProfileNamePreview {
    $pe = $script:pe
    $name = New-StudyComputerName $pe.Code.Text $pe.Site.Text $pe.Laptop.Text
    if (-not $name -and $pe.KeptName -and -not $pe.Code.Text.Trim()) {
        Set-StatusLabel $pe.NamePreview "Keeps the profile's name $($pe.KeptName). Enter the billing code to replace it." 'Warn'
    }
    elseif (-not $name) {
        Set-StatusLabel $pe.NamePreview 'Enter the billing code and site number to name the computer.' ''
        $pe.NamePreview.ForeColor = $script:Theme.Dim
    }
    elseif (Test-ComputerName $name) { Set-StatusLabel $pe.NamePreview "Computer name: $name" 'Good' }
    else { Set-StatusLabel $pe.NamePreview "$name is not a valid name (at most 15 letters, digits or hyphens)" 'Bad' }
}

# The editor's choices, as Get-SiteProfileFields returns them.
function Get-ProfileEditorFields {
    $pe = $script:pe
    $scripts = [ordered]@{}
    foreach ($s in $script:HelperScripts) {
        $choice = [string]$pe.Scripts[$s.Name].SelectedItem
        if ($choice -eq 'On') { $scripts[$s.Name] = $true } elseif ($choice -eq 'Off') { $scripts[$s.Name] = $false }
    }
    if ($pe.KeptScripts) { foreach ($k in $pe.KeptScripts.Keys) { $scripts[$k] = $pe.KeptScripts[$k] } }
    $name = New-StudyComputerName $pe.Code.Text $pe.Site.Text $pe.Laptop.Text
    if (-not $name -and -not $pe.Code.Text.Trim()) { $name = [string]$pe.KeptName }
    $sponsor = [string]$pe.Sponsor.SelectedItem
    if ($sponsor -eq $script:ProfileNone) { $sponsor = '' }
    return [pscustomobject]@{
        Site = $pe.Site.Text; ComputerName = $name; PhotographerPassword = ConvertTo-PhotographerPassword $pe.Photo.Text; Sponsor = $sponsor; ResolveMdm = $pe.Mdm.Checked; Scripts = $scripts
        TimeZone = if ($pe.TimeZone.SelectedItem) { [string]$pe.TimeZone.SelectedItem.Id } else { '' }
        Installers = @($pe.Installers.Controls | Where-Object { $_.Checked } | ForEach-Object { $_.Text })
        Users = @($pe.Users.Items | ForEach-Object { $_.Tag })
    }
}

# Checks the choices, asks where to save (the USB drive by default) and writes the file. The form's Tag gets the path.
function Save-ProfileEditor {
    $pe = $script:pe
    $fields = Get-ProfileEditorFields
    if ($pe.Photo.Text.Trim() -and -not $fields.PhotographerPassword) {
        Show-Message 'The Site Photographer password must contain at least one letter.' 'Warning'
        return
    }
    $pe.Photo.Text = $fields.PhotographerPassword
    if ($pe.Code.Text.Trim() -and -not $pe.Site.Text.Trim()) {
        Show-Message 'Enter the site number, or leave the billing code empty to keep the computer''s name.' 'Warning'
        return
    }
    if ($pe.Laptop.Text.Trim() -notmatch '^\d*$') {
        Show-Message 'The laptop number must be a number: 1 for the first laptop, 2 for a replacement.' 'Warning'
        return
    }
    if ($fields.ComputerName -and $fields.ComputerName -ne $pe.KeptName -and -not (Test-ComputerName $fields.ComputerName)) {
        Show-Message "The computer name $($fields.ComputerName) is not valid (at most 15 letters, digits or hyphens)." 'Warning'
        return
    }
    $save = New-Object System.Windows.Forms.SaveFileDialog
    $save.Title    = 'Save the site profile'
    $save.Filter   = 'Site profile (*.json)|*.json'
    $save.FileName = $script:SiteProfileName
    $dir = if ($pe.Path) { Split-Path -Parent $pe.Path } else { @(@(Get-UsbDriveRoots) + @($scriptDir))[0] }
    if ($dir) { $save.InitialDirectory = $dir }
    if ($save.ShowDialog($pe.Form) -ne [System.Windows.Forms.DialogResult]::OK) { return }
    try {
        Save-SiteProfile $fields $save.FileName
    } catch {
        Show-Message "Could not save $($save.FileName):`n$($_.Exception.Message)" 'Error'
        return
    }
    $pe.Form.Tag = $save.FileName
    $pe.SavedJson = ConvertTo-SiteProfileJson $fields
    if (-not $pe.Standalone) { $pe.Form.DialogResult = [System.Windows.Forms.DialogResult]::OK; return }
    $pe.Path = $save.FileName
    $pe.Form.Text = '{0} - {1}' -f $appTitle, (Split-Path -Leaf $save.FileName)
    Show-Message "Saved $($save.FileName)" 'Information'
}

function Save-SiteProfile($Fields, [string]$Path) {
    [System.IO.File]::WriteAllText($Path, (ConvertTo-SiteProfileJson $Fields), (New-Object System.Text.UTF8Encoding($false)))
    Write-Log "Site profile saved: $Path"
}

# Opens the editor on $Path (a new profile when empty). Returns the saved file's path, or $null when cancelled.
function Show-ProfileEditor([string]$Path) {
    $fields = $null
    if ($Path) {
        $fields = Get-SiteProfileFields ([System.IO.File]::ReadAllText($Path))
        if (-not $fields) { Show-Message "$Path is not a site profile the editor can read." 'Warning'; return $null }
    }
    $dlg = New-ProfileEditor $fields
    $script:pe.Path = $Path
    [void]$dlg.ShowDialog($form)
    $saved = $dlg.Tag
    Remove-ProfileEditor $dlg
    return $saved
}

# Disposes an editor window and forgets the theme roles of its controls.
function Remove-ProfileEditor($Dialog) {
    foreach ($c in @($script:Roles.Keys | Where-Object { $_.FindForm() -eq $Dialog })) { [void]$script:Roles.Remove($c) }
    [void]$script:TitleBarPending.Remove($Dialog)
    $Dialog.Dispose()
}
