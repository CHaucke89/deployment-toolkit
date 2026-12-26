# Main window: form, fonts, layout helpers and the hidden-strip TabControl that holds the pages (see src\tabs).
# ui\Shell.ps1 adds the header, sidebar and status bar once every tab exists.

# The window is DPI aware, so layout numbers are 100% (96 DPI) pixels that the helpers (or Get-Scaled) turn into screen
# pixels. Sizes read back from controls are already screen pixels.
$script:ScreenScale = 1.0
try {
    if (-not ('CdtDpi' -as [type])) {
        Add-Type -Namespace '' -Name CdtDpi -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();'
    }
    [void][CdtDpi]::SetProcessDPIAware()
    $g = [System.Drawing.Graphics]::FromHwnd([IntPtr]::Zero)
    $script:ScreenScale = $g.DpiX / 96
    $g.Dispose()
} catch { }
$script:UiScale = $script:ScreenScale
# DEPLOYTOOLKIT_UI_SCALE lays the window out as if at that scale, fonts included, so CI at 100% can check 150%.
if ($env:DEPLOYTOOLKIT_UI_SCALE) { $script:UiScale = [double]$env:DEPLOYTOOLKIT_UI_SCALE }
$script:FontScale = $script:UiScale / $script:ScreenScale

function Get-Scaled([double]$Px) { return [int][math]::Round($Px * $script:UiScale) }
function Get-Unscaled([double]$Px) { return [int][math]::Round($Px / $script:UiScale) }
function New-Point([double]$X, [double]$Y) { return New-Object System.Drawing.Point((Get-Scaled $X), (Get-Scaled $Y)) }
function New-Size([double]$Width, [double]$Height) { return New-Object System.Drawing.Size((Get-Scaled $Width), (Get-Scaled $Height)) }
function New-UiFont([string]$Name, [double]$Size, [System.Drawing.FontStyle]$Style = 'Regular') {
    return New-Object System.Drawing.Font($Name, [single]($Size * $script:FontScale), $Style)
}

$form = New-Object System.Windows.Forms.Form
$form.Text            = $appTitle
$form.ClientSize      = New-Size 840 600
$form.StartPosition   = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox     = $false
$form.KeyPreview      = $true
if ($isExe) { $form.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon($procPath) }
$form.Add_KeyDown({ param($sender, $e) if ($e.KeyCode -eq 'Escape') { $form.Close() } })

$script:UiFont     = New-UiFont 'Segoe UI' 9
$script:BoldFont   = New-UiFont 'Segoe UI Semibold' 9
$script:HeaderFont = New-UiFont 'Segoe UI' 7.5 'Bold'
$script:MonoFont   = New-UiFont 'Consolas' 9.75
$form.Font = $script:UiFont

# Shell.ps1 frames the pages with a header, sidebar and status bar (each with a 1 px rule); pages fill the rest.
$script:SideWidth    = 180
$script:HeaderHeight = 46
$script:StatusHeight = 25
# All of these are 100% pixels, like the numbers the pages pass to the helpers.
$script:WindowSize = New-Object System.Drawing.Size(840, 600)
$script:PageSize = New-Object System.Drawing.Size(($script:WindowSize.Width - $script:SideWidth - 1),
    ($script:WindowSize.Height - $script:HeaderHeight - $script:StatusHeight - 2))
# Sections span x 20 to 21 px short of the page's right edge.
$script:PageWidth = $script:PageSize.Width - 41
$script:Dot = [string][char]0x25CF

# The pages live in a TabControl whose tab strip is cut off by Shell.ps1, so tabs keep using $tabs.SelectedTab.
$tabs = New-Object System.Windows.Forms.TabControl
$tabs.Appearance = 'FlatButtons'
$tabs.SizeMode   = 'Fixed'
$tabs.ItemSize   = New-Object System.Drawing.Size(0, 1)
# Its strip is hidden, so Tab would seem to stop nowhere.
$tabs.TabStop    = $false

# Adds a page; Shell.ps1 lists it in the sidebar with the Segoe MDL2 Assets glyph $Icon.
function New-Page([string]$Text, [int]$Icon) {
    $p = New-Object System.Windows.Forms.TabPage
    $p.Text = $Text
    $p.Tag  = $Icon
    [void]$tabs.TabPages.Add($p)
    return $p
}

# Shows the page named $Name; $false when there is none.
function Select-Page([string]$Name) {
    $page = @($tabs.TabPages | Where-Object { $_.Text -eq $Name })[0]
    if ($page) { $tabs.SelectedTab = $page }
    return [bool]$page
}

# Theme roles for controls that don't take the default colors (see Set-ControlTheme): Primary, Nav, Dim, Header,
# AccentText, Accent, Line, Side, Surface, Status, EmptyNote, Good, Bad, Warn, BadgeGood, BadgeBad, BadgeWarn.
$script:Roles = New-Object 'System.Collections.Generic.Dictionary[object,string]'
function Set-Role($Control, [string]$Role) {
    if (-not $script:Roles.ContainsKey($Control)) { $Control.Add_Disposed({ [void]$script:Roles.Remove($this) }) }
    $script:Roles[$Control] = $Role
    if ($Role -like 'Badge*') { $Control.Font = $script:HeaderFont; $Control.Padding = New-Object System.Windows.Forms.Padding((Get-Scaled 4), (Get-Scaled 1), (Get-Scaled 4), (Get-Scaled 1)) }
}
function Get-Role($Control) {
    $r = $null
    if ($script:Roles.TryGetValue($Control, [ref]$r)) { return $r }
    return ''
}

function New-Panel($Parent, [string]$Role, [int]$X, [int]$Y, [int]$Width, [int]$Height) {
    $p = New-Object System.Windows.Forms.Panel
    $p.Location = New-Point $X $Y
    $p.Size     = New-Size $Width $Height
    if ($Role) { Set-Role $p $Role }
    $Parent.Controls.Add($p)
    return $p
}

# A -Width gives a fixed-size label instead of one that grows with its text.
# Hovering a label that cuts its text off shows the whole text. Pages may set their own text on it too.
$script:LabelTip = New-Object System.Windows.Forms.ToolTip

function Update-LabelTip($Label) {
    $cut = $Label.GetPreferredSize((New-Object System.Drawing.Size($Label.Width, 0))).Height -gt $Label.Height
    $script:LabelTip.SetToolTip($Label, $(if ($cut) { $Label.Text } else { '' }))
}

# Status labels taller than one line keep Set-StatusLabel's dot in a column of its own, so wrapped text lines up under itself.
$script:StatusDots = New-Object 'System.Collections.Generic.Dictionary[object,object]'

# A label taller than one line wraps its text and centers it vertically, to sit beside a button.
function New-Label($Parent, [string]$Text, [int]$X, [int]$Y, [string]$Role, [int]$Width, [int]$Height = 18, [switch]$Ellipsis) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text     = $Text
    $l.Location = New-Point $X $Y
    if ($Width) { $l.Size = New-Size $Width $Height } else { $l.AutoSize = $true }
    if ($Height -gt 18) {
        $l.TextAlign = 'MiddleLeft'
        $one = New-Object System.Drawing.Size([int]::MaxValue, [int]::MaxValue)
        $indent = [System.Windows.Forms.TextRenderer]::MeasureText("$script:Dot ", $script:UiFont, $one, 'NoPadding').Width
        $dot = New-Object System.Windows.Forms.Label
        $dot.Location = $l.Location
        $dot.Size     = New-Object System.Drawing.Size($indent, (Get-Scaled 18))
        $Parent.Controls.Add($dot)
        $dot.Visible  = $false
        $script:StatusDots[$l] = $dot
    }
    if ($Ellipsis) {
        $l.AutoEllipsis = $true
        $l.Add_TextChanged({ Update-LabelTip $this })
    }
    if ($Role) { Set-Role $l $Role }
    $Parent.Controls.Add($l)
    return $l
}

# Outlines the focused button or check box. ShowFocusCues (protected, hence reflection) is false until the keyboard is used.
$script:FocusCues = [System.Windows.Forms.Control].GetProperty('ShowFocusCues', [System.Reflection.BindingFlags]'Instance, NonPublic')
function Show-FocusRing($Control, $Graphics, $Color = $script:Theme.Accent, [int]$Left = 0) {
    if (-not $Control.Focused -or -not $script:FocusCues.GetValue($Control, $null)) { return }
    $width = Get-Scaled 2
    $pen = New-Object System.Drawing.Pen($Color, $width)
    $pen.Alignment = 'Inset'
    $Graphics.DrawRectangle($pen, $Left, 0, ($Control.Width - $Left - 1), ($Control.Height - 1))
    $pen.Dispose()
}

function New-Button($Parent, [string]$Text, [int]$X, [int]$Y, [int]$Width = 132, [switch]$Primary) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text     = $Text
    $b.Location = New-Point $X $Y
    $b.Size     = New-Size $Width 29
    if ($Primary) { Set-Role $b 'Primary' }
    # Flat buttons don't look disabled on their own, so the theme restyles them when this changes.
    $b.Add_EnabledChanged({ Set-ControlTheme $this })
    # Windows picks its own color for disabled text, unreadable in the dark theme, so draw over it in the theme's.
    $b.Add_Paint({
        param($sender, $e)
        if ($sender.Enabled) {
            Show-FocusRing $sender $e.Graphics $(if ((Get-Role $sender) -eq 'Primary') { $script:Theme.AccentText } else { $script:Theme.Accent })
            return
        }
        $r = [System.Drawing.Rectangle]::Inflate($sender.ClientRectangle, -2, -2)
        $back = New-Brush $sender.BackColor
        $e.Graphics.FillRectangle($back, $r)
        $back.Dispose()
        [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $sender.Text, $sender.Font, $r, $sender.ForeColor, $script:CenterFlags)
    })
    $Parent.Controls.Add($b)
    return $b
}

# Drawn in the theme's colors: Windows' own flat check mark barely shows in the dark theme.
function New-CheckBox($Parent, [string]$Text, [int]$X, [int]$Y) {
    $c = New-Object System.Windows.Forms.CheckBox
    $c.Text        = $Text
    $c.UseMnemonic = $false
    $c.Location    = New-Point $X $Y
    $textWidth = [System.Windows.Forms.TextRenderer]::MeasureText($Text, $script:UiFont).Width
    $c.Size = New-Object System.Drawing.Size(($textWidth + (Get-Scaled 22)), (Get-Scaled 19))
    $c.Add_Paint({
        param($sender, $e)
        $t = $script:Theme
        $g = $e.Graphics
        $g.Clear($sender.BackColor)
        $d = Get-Scaled 12
        $y = [int](($sender.Height - $d) / 2)
        $fill = New-Brush $(if ($sender.Checked) { $t.Accent } else { $t.Input })
        $edge = New-Object System.Drawing.Pen($(if ($sender.Checked) { $t.Accent } else { $t.Dim }))
        $g.FillRectangle($fill, 0, $y, $d, $d)
        $g.DrawRectangle($edge, 0, $y, $d, $d)
        if ($sender.Checked) {
            $g.SmoothingMode = 'AntiAlias'
            $mark = New-Object System.Drawing.Pen($t.AccentText, (Get-Scaled 2))
            $points = foreach ($p in @(0.2, 0.5), @(0.42, 0.72), @(0.82, 0.28)) { New-Object System.Drawing.PointF(($p[0] * $d), ($y + $p[1] * $d)) }
            $g.DrawLines($mark, [System.Drawing.PointF[]]$points)
            $mark.Dispose()
            $g.SmoothingMode = 'Default'
        }
        $fill.Dispose(); $edge.Dispose()
        $left = Get-Scaled 19
        $r = New-Object System.Drawing.Rectangle($left, 0, ($sender.Width - $left), $sender.Height)
        [System.Windows.Forms.TextRenderer]::DrawText($g, $sender.Text, $sender.Font, $r, $sender.ForeColor, $script:CellFlags)
        Show-FocusRing $sender $g $t.Accent (Get-Scaled 15)
    })
    $Parent.Controls.Add($c)
    return $c
}

function Set-Mono($Control) { $Control.Font = $script:MonoFont }

function New-ListBox($Parent, [int]$X, [int]$Y, [int]$Width, [int]$Height) {
    $l = New-Object System.Windows.Forms.ListBox
    $l.IntegralHeight = $false
    $l.Location = New-Point $X $Y
    $l.Size     = New-Size $Width $Height
    $Parent.Controls.Add($l)
    return $l
}

# A dimmed line over a list that has nothing to show; '' removes it.
$script:EmptyNotes = New-Object 'System.Collections.Generic.Dictionary[object,object]'
function Set-EmptyNote($List, [string]$Text) {
    $note = $null
    if (-not $script:EmptyNotes.TryGetValue($List, [ref]$note)) {
        if (-not $Text) { return }
        $note = New-Label $List.Parent '' 0 0 'EmptyNote'
        $top = if ($List -is [System.Windows.Forms.ListView]) { 29 } else { 5 }
        $note.Location = New-Object System.Drawing.Point(($List.Left + (Get-Scaled 6)), ($List.Top + (Get-Scaled $top)))
        $note.BringToFront()
        Set-ControlTheme $note
        $script:EmptyNotes[$List] = $note
    }
    $note.Text    = $Text
    $note.Visible = [bool]$Text
}

# Owner-drawn lists don't work out how far they scroll sideways.
function Update-ListExtent($List) {
    $width = 0
    foreach ($item in $List.Items) {
        $width = [math]::Max($width, [System.Windows.Forms.TextRenderer]::MeasureText($List.GetItemText($item), $List.Font).Width)
    }
    $List.HorizontalExtent = $width + (Get-Scaled 4)
}

function New-ComboBox($Parent, [int]$X, [int]$Y, [int]$Width) {
    $c = New-Object System.Windows.Forms.ComboBox
    $c.DropDownStyle = 'DropDownList'
    $c.Location = New-Point $X $Y
    $c.Size     = New-Size $Width 24
    $Parent.Controls.Add($c)
    $c.BringToFront()
    return $c
}

function New-TextBox($Parent, [int]$X, [int]$Y, [int]$Width, [switch]$Mono) {
    $t = New-Object System.Windows.Forms.TextBox
    $t.Location = New-Point $X $Y
    $t.Size     = New-Size $Width 23
    if ($Mono) { Set-Mono $t }
    $Parent.Controls.Add($t)
    # Controls added first are drawn on top, so a label above would cover the box's edge.
    $t.BringToFront()
    return $t
}

# Section on a page: a small uppercase heading with a rule. Content starts at y 26.
function New-Section($Page, [string]$Text, [int]$Y, [int]$Height, [int]$X = 20, [int]$Width = $script:PageWidth) {
    $p = New-Panel $Page '' $X $Y $Width $Height
    $h = New-Label $p $Text.ToUpper() 0 0 'Header'
    $h.Font = $script:HeaderFont
    $lineX = (Get-Unscaled $h.PreferredWidth) + 6
    [void](New-Panel $p 'Line' $lineX 8 ($Width - $lineX) 1)
    return $p
}

# Details list, by default under a section heading; $Columns holds (name, width) pairs.
function New-ListView($Parent, [int]$Height, [object[]]$Columns, [int]$X = 0, [int]$Y = 26, [int]$Width = $script:PageWidth) {
    $lv = New-Object System.Windows.Forms.ListView
    $lv.View          = 'Details'
    $lv.FullRowSelect = $true
    $lv.HeaderStyle   = 'Nonclickable'
    $lv.Location      = New-Point $X $Y
    $lv.Size          = New-Size $Width $Height
    foreach ($c in $Columns) { [void]$lv.Columns.Add($c[0], (Get-Scaled $c[1])) }
    $Parent.Controls.Add($lv)
    return $lv
}

function Add-ListRow($ListView, [string[]]$Cells, $Tag) {
    $item = New-Object System.Windows.Forms.ListViewItem($Cells[0])
    foreach ($c in @($Cells | Select-Object -Skip 1)) { [void]$item.SubItems.Add($c) }
    $item.Tag = $Tag
    [void]$ListView.Items.Add($item)
}

# Pressing Enter in a text box clicks its action button (if enabled), without the error beep.
function Set-EnterButton($TextBox, $Button) {
    $TextBox.Tag = $Button
    $TextBox.Add_KeyDown({
        param($sender, $e)
        if ($e.KeyCode -ne 'Enter') { return }
        $e.SuppressKeyPress = $true
        if ($this.Tag.Enabled) { $this.Tag.PerformClick() }
    })
}

# Status text in the theme's color for $State: 'Good', 'Warn' or 'Bad' (with a dot), 'Dim', or none for plain text.
function Set-StatusLabel($Label, [string]$Text, [string]$State) {
    $hasDot = $State -in 'Good', 'Warn', 'Bad'
    $color = if ($State) { $script:Theme[$State] } else { $script:Theme.Text }
    Set-Role $Label $State
    $dot = $null
    if ($script:StatusDots.TryGetValue($Label, [ref]$dot)) {
        # Without a dot the text takes the dot's column too.
        $right = $Label.Right
        $Label.Left  = if ($hasDot) { $dot.Right } else { $dot.Left }
        $Label.Width = $right - $Label.Left
        $Label.Text = $Text
        Set-Role $dot $State
        $dot.Text = $script:Dot
        $dot.Visible = $hasDot
        $dot.ForeColor = $color
        # Level with the first line of the vertically centered text.
        # The label's own measure wraps exactly as it draws.
        $h = $Label.GetPreferredSize((New-Object System.Drawing.Size($Label.Width, 0))).Height
        $dot.Top = $Label.Top + [math]::Max(0, [int](($Label.Height - $h) / 2))
    } else {
        $Label.Text = if ($hasDot) { "$script:Dot  $Text" } else { $Text }
    }
    $Label.ForeColor = $color
}
