# Main window: form, fonts, layout helpers and the hidden-strip TabControl that holds the pages (see src\tabs).
# ui\Shell.ps1 adds the header, sidebar and status bar once every tab exists.

$form = New-Object System.Windows.Forms.Form
$form.Text            = $appTitle
$form.ClientSize      = New-Object System.Drawing.Size(840, 600)
$form.StartPosition   = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox     = $false
$form.KeyPreview      = $true
if ($isExe) { $form.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon($procPath) }
$form.Add_KeyDown({ param($sender, $e) if ($e.KeyCode -eq 'Escape') { $form.Close() } })

$script:UiFont     = New-Object System.Drawing.Font('Segoe UI', 9)
$script:BoldFont   = New-Object System.Drawing.Font('Segoe UI Semibold', 9)
$script:HeaderFont = New-Object System.Drawing.Font('Segoe UI', 7.5, [System.Drawing.FontStyle]::Bold)
$script:MonoFont   = New-Object System.Drawing.Font('Consolas', 9.75)
$form.Font = $script:UiFont

# Shell.ps1 frames the pages with a header, sidebar and status bar (each with a 1 px rule); pages fill the rest.
$script:SideWidth    = 180
$script:HeaderHeight = 46
$script:StatusHeight = 25
$script:PageSize = New-Object System.Drawing.Size(($form.ClientSize.Width - $script:SideWidth - 1),
    ($form.ClientSize.Height - $script:HeaderHeight - $script:StatusHeight - 2))
# Sections span x 20 to 21 px short of the page's right edge.
$script:PageWidth = $script:PageSize.Width - 41
$script:Dot = [string][char]0x25CF

# The pages live in a TabControl whose tab strip is cut off by Shell.ps1, so tabs keep using $tabs.SelectedTab.
$tabs = New-Object System.Windows.Forms.TabControl
$tabs.Appearance = 'FlatButtons'
$tabs.SizeMode   = 'Fixed'
$tabs.ItemSize   = New-Object System.Drawing.Size(0, 1)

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
# AccentText, Accent, Line, Side, Surface, Status, Good, Bad, Warn, BadgeGood, BadgeBad, BadgeWarn.
$script:Roles = New-Object 'System.Collections.Generic.Dictionary[object,string]'
function Set-Role($Control, [string]$Role) {
    if (-not $script:Roles.ContainsKey($Control)) { $Control.Add_Disposed({ [void]$script:Roles.Remove($this) }) }
    $script:Roles[$Control] = $Role
    if ($Role -like 'Badge*') { $Control.Font = $script:HeaderFont; $Control.Padding = New-Object System.Windows.Forms.Padding(4, 1, 4, 1) }
}
function Get-Role($Control) {
    $r = $null
    if ($script:Roles.TryGetValue($Control, [ref]$r)) { return $r }
    return ''
}

function New-Panel($Parent, [string]$Role, [int]$X, [int]$Y, [int]$Width, [int]$Height) {
    $p = New-Object System.Windows.Forms.Panel
    $p.Location = New-Object System.Drawing.Point($X, $Y)
    $p.Size     = New-Object System.Drawing.Size($Width, $Height)
    if ($Role) { Set-Role $p $Role }
    $Parent.Controls.Add($p)
    return $p
}

# A -Width gives a fixed-size label instead of one that grows with its text.
# Hovering a label that cuts its text off shows the whole text. Pages may set their own text on it too.
$script:LabelTip = New-Object System.Windows.Forms.ToolTip

function Update-LabelTip($Label) {
    $fit = New-Object System.Drawing.Size($Label.Width, [int]::MaxValue)
    $size = [System.Windows.Forms.TextRenderer]::MeasureText($Label.Text, $Label.Font, $fit, 'WordBreak')
    $cut = ($size.Width -gt $Label.Width) -or ($size.Height -gt $Label.Height)
    $script:LabelTip.SetToolTip($Label, $(if ($cut) { $Label.Text } else { '' }))
}

# Status labels taller than one line keep Set-StatusLabel's dot in a column of its own, so wrapped text lines up under itself.
$script:StatusDots = New-Object 'System.Collections.Generic.Dictionary[object,object]'

# A label taller than one line wraps its text and centers it vertically, to sit beside a button.
function New-Label($Parent, [string]$Text, [int]$X, [int]$Y, [string]$Role, [int]$Width, [int]$Height = 18, [switch]$Ellipsis) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text     = $Text
    $l.Location = New-Object System.Drawing.Point($X, $Y)
    if ($Width) { $l.Size = New-Object System.Drawing.Size($Width, $Height) } else { $l.AutoSize = $true }
    if ($Height -gt 18) {
        $l.TextAlign = 'MiddleLeft'
        $indent = [System.Windows.Forms.TextRenderer]::MeasureText("$script:Dot ", $script:UiFont).Width
        $dot = New-Object System.Windows.Forms.Label
        $dot.Location = $l.Location
        $dot.Size     = New-Object System.Drawing.Size($indent, $Height)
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

function New-Button($Parent, [string]$Text, [int]$X, [int]$Y, [int]$Width = 132, [switch]$Primary) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text     = $Text
    $b.Location = New-Object System.Drawing.Point($X, $Y)
    $b.Size     = New-Object System.Drawing.Size($Width, 29)
    if ($Primary) { Set-Role $b 'Primary' }
    # Flat buttons don't look disabled on their own, so the theme restyles them when this changes.
    $b.Add_EnabledChanged({ Set-ControlTheme $this })
    $Parent.Controls.Add($b)
    return $b
}

function Set-Mono($Control) { $Control.Font = $script:MonoFont }

function New-ListBox($Parent, [int]$X, [int]$Y, [int]$Width, [int]$Height) {
    $l = New-Object System.Windows.Forms.ListBox
    $l.IntegralHeight = $false
    $l.Location = New-Object System.Drawing.Point($X, $Y)
    $l.Size     = New-Object System.Drawing.Size($Width, $Height)
    $Parent.Controls.Add($l)
    return $l
}

function New-ComboBox($Parent, [int]$X, [int]$Y, [int]$Width) {
    $c = New-Object System.Windows.Forms.ComboBox
    $c.DropDownStyle = 'DropDownList'
    $c.Location = New-Object System.Drawing.Point($X, $Y)
    $c.Size     = New-Object System.Drawing.Size($Width, 24)
    $Parent.Controls.Add($c)
    return $c
}

function New-TextBox($Parent, [int]$X, [int]$Y, [int]$Width, [switch]$Mono) {
    $t = New-Object System.Windows.Forms.TextBox
    $t.Location = New-Object System.Drawing.Point($X, $Y)
    $t.Size     = New-Object System.Drawing.Size($Width, 23)
    if ($Mono) { Set-Mono $t }
    $Parent.Controls.Add($t)
    return $t
}

# Section on a page: a small uppercase heading with a rule. Content starts at y 26.
function New-Section($Page, [string]$Text, [int]$Y, [int]$Height, [int]$X = 20, [int]$Width = $script:PageWidth) {
    $p = New-Panel $Page '' $X $Y $Width $Height
    $h = New-Label $p $Text.ToUpper() 0 0 'Header'
    $h.Font = $script:HeaderFont
    $lineX = $h.PreferredWidth + 6
    [void](New-Panel $p 'Line' $lineX 8 ($Width - $lineX) 1)
    return $p
}

# Details list, by default under a section heading; $Columns holds (name, width) pairs.
function New-ListView($Parent, [int]$Height, [object[]]$Columns, [int]$X = 0, [int]$Y = 26, [int]$Width = $script:PageWidth) {
    $lv = New-Object System.Windows.Forms.ListView
    $lv.View          = 'Details'
    $lv.FullRowSelect = $true
    $lv.HeaderStyle   = 'Nonclickable'
    $lv.Location      = New-Object System.Drawing.Point($X, $Y)
    $lv.Size          = New-Object System.Drawing.Size($Width, $Height)
    foreach ($c in $Columns) { [void]$lv.Columns.Add($c[0], $c[1]) }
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
        $fit = New-Object System.Drawing.Size($Label.Width, [int]::MaxValue)
        $h = [System.Windows.Forms.TextRenderer]::MeasureText($Text, $Label.Font, $fit, 'WordBreak').Height
        $dot.Padding = New-Object System.Windows.Forms.Padding(0, [math]::Max(0, [int](($Label.Height - $h) / 2)), 0, 0)
    } else {
        $Label.Text = if ($hasDot) { "$script:Dot  $Text" } else { $Text }
    }
    $Label.ForeColor = $color
}
