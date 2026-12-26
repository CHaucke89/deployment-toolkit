# Light/dark theme. Tabs use Set-StatusLabel (MainWindow.ps1) for status text and Set-Role for other non-default colors.
# Message boxes and file dialogs are drawn by Windows and keep the system look.

$script:SettingsFile = Join-Path $script:DataDir 'settings.json'

# Shorthand for an RGB color in the palettes below.
function C([int]$R, [int]$G, [int]$B) { [System.Drawing.Color]::FromArgb($R, $G, $B) }

$script:Themes = @{
    Light = @{
        Name = 'Light'; Dark = $false
        Back = C 243 244 246; Side = C 232 234 238; Surface = C 255 255 255
        Input = C 255 255 255; Text = C 31 35 41; Dim = C 90 99 114
        Border = C 196 201 209; Line = C 214 217 223; Button = C 255 255 255
        Hover = C 223 227 233; Accent = C 8 100 176; AccentHover = C 6 84 148
        AccentText = C 255 255 255; AccentDim = C 206 229 246; Good = C 21 128 61; Bad = C 198 40 40
        Warn = C 180 83 9; GoodBack = C 220 252 231; BadBack = C 254 226 226
        WarnBack = C 254 243 199; Link = C 8 104 180
    }
    Dark = @{
        Name = 'Dark'; Dark = $true
        Back = C 27 29 33; Side = C 20 21 24; Surface = C 38 41 47
        Input = C 22 24 27; Text = C 230 232 235; Dim = C 158 166 179
        Border = C 58 63 71; Line = C 51 55 62; Button = C 43 47 53
        Hover = C 53 58 66; Accent = C 59 158 255; AccentHover = C 90 174 255
        AccentText = C 11 18 32; AccentDim = C 20 48 82; Good = C 74 222 128; Bad = C 248 113 113
        Warn = C 251 191 36; GoodBack = C 23 58 38; BadBack = C 63 29 29
        WarnBack = C 61 47 16; Link = C 120 180 255
    }
}

function Get-ThemeSetting {
    try {
        if (Test-Path -LiteralPath $script:SettingsFile) {
            $saved = (Get-Content -LiteralPath $script:SettingsFile -Raw | ConvertFrom-Json).Theme
            if ($script:Themes.ContainsKey([string]$saved)) { return [string]$saved }
        }
    } catch { Write-Log "Could not read $($script:SettingsFile): $($_.Exception.Message)" 'WARN' }
    return 'Light'
}

function Save-ThemeSetting([string]$Name) {
    try {
        $dir = Split-Path -Parent $script:SettingsFile
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        Set-Content -LiteralPath $script:SettingsFile -Value (@{ Theme = $Name } | ConvertTo-Json) -Encoding UTF8
    } catch { Write-Log "Could not save $($script:SettingsFile): $($_.Exception.Message)" 'WARN' }
}

$script:Theme = $script:Themes[(Get-ThemeSetting)]

# Scriptblocks run after every theme change, for anything the generic pass can't know (such as legend text).
$script:ThemeHooks = New-Object System.Collections.Generic.List[scriptblock]
function Add-ThemeHook([scriptblock]$Hook) { $script:ThemeHooks.Add($Hook) }

# Dark scroll bars, drop-downs and title bar (Windows 10 1809+). Compiled on first use; older Windows just keeps the light ones.
function Set-NativeTheme($Control, [bool]$Dark, [bool]$TitleBar = $false) {
    # Light is the Windows default, so there is nothing to undo until Dark has been applied once.
    if (-not $Dark -and -not ('CdtThemeNative' -as [type])) { return }
    try {
        if (-not ('CdtThemeNative' -as [type])) {
            Add-Type -Namespace '' -Name CdtThemeNative -MemberDefinition @'
[DllImport("uxtheme.dll", CharSet = CharSet.Unicode)] public static extern int SetWindowTheme(IntPtr h, string app, string idList);
[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr h, int attr, ref int value, int size);
'@
        }
        if ($TitleBar) {
            $on = [int]$Dark
            # 20 is DWMWA_USE_IMMERSIVE_DARK_MODE; builds before 20H1 used 19.
            if ([CdtThemeNative]::DwmSetWindowAttribute($Control.Handle, 20, [ref]$on, 4) -ne 0) {
                [void][CdtThemeNative]::DwmSetWindowAttribute($Control.Handle, 19, [ref]$on, 4)
            }
        } else {
            $name = if (-not $Dark) { 'Explorer' } elseif ($Control -is [System.Windows.Forms.ComboBox]) { 'DarkMode_CFD' } else { 'DarkMode_Explorer' }
            # An empty id list (which PowerShell makes of $null) turns the control's theme off. Detail lists want that:
            # Windows' theme draws column lines through their empty space.
            $ids = if ($Control -is [System.Windows.Forms.ListView]) { '' } else { [NullString]::Value }
            [void][CdtThemeNative]::SetWindowTheme($Control.Handle, $name, $ids)
        }
    } catch { }
}

$script:TitleBarPending = New-Object System.Collections.Generic.HashSet[object]

function New-Brush($Color) { [System.Drawing.SolidBrush]::new($Color) }

$script:CellFlags   = [System.Windows.Forms.TextFormatFlags]'Left, VerticalCenter, EndEllipsis, NoPrefix'
$script:CenterFlags = [System.Windows.Forms.TextFormatFlags]'HorizontalCenter, VerticalCenter, NoPrefix'

# Owner-drawn because Windows always draws column headers light. In a 'Status' list, each row's Tag ('Good', 'Bad', 'Warn'
# or $null) is drawn as a dot in column 0 and a badge holding column 2's text.
function Initialize-ListViewTheme($ListView) {
    if ($ListView.OwnerDraw) { return }
    # A blank image list sets the row height.
    $rows = New-Object System.Windows.Forms.ImageList
    $rows.ImageSize = New-Object System.Drawing.Size(1, (Get-Scaled 20))
    $ListView.SmallImageList = $rows
    $ListView.OwnerDraw = $true
    # The header past the last column can't be owner-drawn, so the last column fills it.
    $ListView.Columns[$ListView.Columns.Count - 1].Width = -2

    $ListView.Add_DrawColumnHeader({
        param($sender, $e)
        $t = $script:Theme
        $back = New-Brush $t.Side
        $line = New-Object System.Drawing.Pen($t.Line)
        $e.Graphics.FillRectangle($back, $e.Bounds)
        $e.Graphics.DrawLine($line, $e.Bounds.Left, $e.Bounds.Bottom - 1, $e.Bounds.Right, $e.Bounds.Bottom - 1)
        $text = New-Object System.Drawing.Rectangle(($e.Bounds.X + (Get-Scaled 8)), $e.Bounds.Y, ($e.Bounds.Width - (Get-Scaled 10)), $e.Bounds.Height)
        [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $e.Header.Text.ToUpper(), $script:HeaderFont, $text, $t.Dim, $script:CellFlags)
        $back.Dispose(); $line.Dispose()
    })
    $ListView.Add_DrawItem({ param($sender, $e) $e.DrawDefault = $false })
    $ListView.Add_DrawSubItem({
        param($sender, $e)
        $t = $script:Theme
        $g = $e.Graphics
        $b = $e.Bounds
        $back = New-Brush $(if ($e.Item.Selected) { $t.Hover } else { $t.Input })
        $g.FillRectangle($back, $b)
        $back.Dispose()
        $state = [string]$e.Item.Tag
        $statusList = (Get-Role $sender) -eq 'Status'
        $font = if ($e.ColumnIndex -eq 1 -and $statusList) { $script:MonoFont } else { $sender.Font }
        $textX = $b.X + (Get-Scaled 8)
        if ($statusList -and $e.ColumnIndex -eq 0) {
            $textX = $b.X + (Get-Scaled 22)
            if ($state) {
                $g.SmoothingMode = 'AntiAlias'
                $dot = New-Brush $t[$state]
                $d = Get-Scaled 8
                $g.FillEllipse($dot, ($b.X + $d), ($b.Y + [int](($b.Height - $d) / 2)), $d, $d)
                $dot.Dispose()
                $g.SmoothingMode = 'Default'
            }
        }
        if ($statusList -and $e.ColumnIndex -eq 2) {
            if ($state) {
                $label = $e.SubItem.Text
                $size = [System.Windows.Forms.TextRenderer]::MeasureText($label, $script:HeaderFont)
                $h = Get-Scaled 16
                $badge = New-Object System.Drawing.Rectangle(($b.X + (Get-Scaled 8)), ($b.Y + [int](($b.Height - $h) / 2)), ($size.Width + (Get-Scaled 4)), $h)
                $fill = New-Brush $t["${state}Back"]
                $g.FillRectangle($fill, $badge)
                $fill.Dispose()
                [System.Windows.Forms.TextRenderer]::DrawText($g, $label, $script:HeaderFont, $badge, $t[$state], $script:CenterFlags)
            }
        } else {
            $rect = New-Object System.Drawing.Rectangle($textX, $b.Y, ($b.Right - $textX - (Get-Scaled 2)), $b.Height)
            [System.Windows.Forms.TextRenderer]::DrawText($g, $e.SubItem.Text, $font, $rect, $t.Text, $script:CellFlags)
        }
        $line = New-Object System.Drawing.Pen($t.Line)
        $g.DrawLine($line, $b.Left, $b.Bottom - 1, $b.Right, $b.Bottom - 1)
        $line.Dispose()
    })
}

# Combo boxes draw their own items; Windows otherwise paints the selected text white-on-blue whatever the colors.
function Initialize-ComboTheme($Combo) {
    if ($Combo.DrawMode -ne 'Normal') { return }
    $Combo.DrawMode = 'OwnerDrawFixed'
    $Combo.ItemHeight = Get-Scaled 18
    $Combo.Add_DrawItem({
        param($sender, $e)
        $t = $script:Theme
        $edit = ($e.State -band [System.Windows.Forms.DrawItemState]::ComboBoxEdit) -ne 0
        $selected = ($e.State -band [System.Windows.Forms.DrawItemState]::Selected) -ne 0
        $hot = $selected -and -not $edit
        $back = New-Brush $(if ($hot) { $t.Accent } else { $t.Input })
        $e.Graphics.FillRectangle($back, $e.Bounds)
        $back.Dispose()
        if ($e.Index -lt 0) { return }
        $fore = if ($hot) { $t.AccentText } elseif ($sender.Enabled) { $t.Text } else { $t.Dim }
        $r = New-Object System.Drawing.Rectangle(($e.Bounds.X + (Get-Scaled 3)), $e.Bounds.Y, ($e.Bounds.Width - (Get-Scaled 3)), $e.Bounds.Height)
        [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $sender.GetItemText($sender.Items[$e.Index]), $sender.Font, $r, $fore, $script:CellFlags)
    })
}

# Windows would mark the selected row in its own blue.
function Initialize-ListBoxTheme($List) {
    if ($List.DrawMode -ne 'Normal') { return }
    $List.DrawMode = 'OwnerDrawFixed'
    $List.ItemHeight = Get-Scaled 18
    $List.Add_DrawItem({
        param($sender, $e)
        if ($e.Index -lt 0) { return }
        $t = $script:Theme
        $selected = ($e.State -band [System.Windows.Forms.DrawItemState]::Selected) -ne 0
        $back = New-Brush $(if ($selected) { $t.Accent } else { $t.Input })
        $e.Graphics.FillRectangle($back, $e.Bounds)
        $back.Dispose()
        $r = $e.Bounds
        $r.X += Get-Scaled 2
        $r.Width = [math]::Max($r.Width, $sender.HorizontalExtent)
        $fore = if ($selected) { $t.AccentText } else { $t.Text }
        [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $sender.GetItemText($sender.Items[$e.Index]), $e.Font, $r, $fore, $script:CellFlags)
        $e.DrawFocusRectangle()
    })
}

# Applies the active palette to a control and all its children.
function Set-ControlTheme($Control) {
    $t = $script:Theme
    $dark = $t.Dark
    $role = Get-Role $Control

    if ($Control -is [System.Windows.Forms.Button]) {
        $Control.FlatStyle = 'Flat'
        $Control.FlatAppearance.BorderSize = 1
        if ($role -eq 'Nav') {
            # Update-Nav (Shell.ps1) sets the other colors after every theme change.
            $Control.FlatAppearance.BorderSize = 0
            $Control.FlatAppearance.MouseDownBackColor = $t.Hover
        } elseif ($role -like 'Badge*') {
            $Control.FlatAppearance.BorderSize = 0
            $Control.BackColor = $t[$role.Substring(5) + 'Back']
            $Control.ForeColor = $t[$role.Substring(5)]
            $Control.FlatAppearance.MouseOverBackColor = $Control.BackColor
            $Control.FlatAppearance.MouseDownBackColor = $Control.BackColor
        } elseif (-not $Control.Enabled) {
            $Control.BackColor = $t.Back
            $Control.ForeColor = $t.Dim
            $Control.FlatAppearance.BorderColor = $t.Line
        } elseif ($role -eq 'Primary') {
            $Control.BackColor = $t.Accent
            $Control.ForeColor = $t.AccentText
            $Control.FlatAppearance.BorderColor = $t.Accent
            $Control.FlatAppearance.MouseOverBackColor = $t.AccentHover
            $Control.FlatAppearance.MouseDownBackColor = $t.AccentHover
        } else {
            $Control.BackColor = $t.Button
            $Control.ForeColor = $t.Text
            $Control.FlatAppearance.BorderColor = $t.Border
            $Control.FlatAppearance.MouseOverBackColor = $t.Hover
            $Control.FlatAppearance.MouseDownBackColor = $t.Border
        }
    } elseif ($Control -is [System.Windows.Forms.ButtonBase]) {
        $Control.ResetBackColor()
        $Control.ForeColor = if ($role -eq 'Dim') { $t.Dim } else { $t.Text }
    } elseif ($Control -is [System.Windows.Forms.TextBoxBase] -or $Control -is [System.Windows.Forms.ListBox] -or
              $Control -is [System.Windows.Forms.ListView] -or $Control -is [System.Windows.Forms.ComboBox]) {
        $Control.BackColor = $t.Input
        $Control.ForeColor = $t.Text
        if ($Control -is [System.Windows.Forms.ComboBox]) { Initialize-ComboTheme $Control }
        else { $Control.BorderStyle = 'FixedSingle' }
        Set-NativeTheme $Control $dark
        if ($Control -is [System.Windows.Forms.ListView]) {
            Initialize-ListViewTheme $Control
        }
        if ($Control -is [System.Windows.Forms.ListBox]) { Initialize-ListBoxTheme $Control }
    } elseif ($Control -is [System.Windows.Forms.TabPage]) {
        $Control.UseVisualStyleBackColor = $false
        $Control.BackColor = $t.Back
    } elseif ($Control -is [System.Windows.Forms.Form]) {
        $Control.BackColor = $t.Back
        $Control.ForeColor = $t.Text
        # Reading Handle would create a hidden window (the progress window) that a later ShowDialog() can pick
        # as its owner, so a form without a handle gets its title bar when the handle is created.
        if ($Control.IsHandleCreated) { Set-NativeTheme $Control $dark $true }
        elseif ($script:TitleBarPending.Add($Control)) {
            $Control.Add_HandleCreated({ Set-NativeTheme $this $script:Theme.Dark $true })
            $Control.Add_Disposed({ [void]$script:TitleBarPending.Remove($this) })
        }
    } else {
        switch -Wildcard ($role) {
            'Side'    { $Control.BackColor = $t.Side }
            'Surface' { $Control.BackColor = $t.Surface }
            'Line'    { $Control.BackColor = $t.Line }
            'Accent'  { $Control.BackColor = $t.Accent }
            'EmptyNote' { $Control.BackColor = $t.Input }
            'Badge*'  { $Control.BackColor = $t[$role.Substring(5) + 'Back']; $Control.ForeColor = $t[$role.Substring(5)] }
            default   { $Control.ResetBackColor() }
        }
        if ($Control -is [System.Windows.Forms.FlowLayoutPanel]) { Set-NativeTheme $Control $dark }
        if ($role -in 'Dim', 'Header', 'EmptyNote') { $Control.ForeColor = $t.Dim }
        elseif ($role -eq 'AccentText') { $Control.ForeColor = $t.Accent }
        elseif ($role -in 'Good', 'Bad', 'Warn') { $Control.ForeColor = $t[$role] }
        elseif ($role -notlike 'Badge*') { $Control.ForeColor = $t.Text }
    }

    if ($Control -is [System.Windows.Forms.LinkLabel]) {
        $Control.LinkColor = $t.Link
        $Control.ActiveLinkColor = $t.Link
        $Control.VisitedLinkColor = $t.Link
    }

    foreach ($child in $Control.Controls) { Set-ControlTheme $child }
}

# Switches the whole toolkit (main window and progress window) to the named theme and saves the choice.
function Set-Theme([string]$Name, [bool]$Save = $true) {
    $script:Theme = $script:Themes[$Name]
    $form.SuspendLayout()
    try {
        Set-ControlTheme $form
        Set-ControlTheme $status
        foreach ($hook in $script:ThemeHooks) { & $hook }
    } finally {
        $form.ResumeLayout()
        $form.Refresh()
    }
    if ($Save) {
        Save-ThemeSetting $Name
        Write-Log "Theme set to $Name"
    }
}

# The 'Dark theme' check box. Set-Theme restyles $form, which is the editor window in Profile-Editor.ps1.
function New-ThemeToggle($Parent, [int]$X, [int]$Y, [string]$Role) {
    $c = New-CheckBox $Parent 'Dark theme' $X $Y
    $c.Checked = $script:Theme.Dark
    if ($Role) { Set-Role $c $Role }
    $c.Add_CheckedChanged({
        $name = if ($this.Checked) { 'Dark' } else { 'Light' }
        if ($name -ne $script:Theme.Name) { Set-Theme $name }
    })
    return $c
}
