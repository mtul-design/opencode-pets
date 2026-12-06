$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

if ($env:OPENCODE_PETS_HIDE_CONSOLE -eq '1') {
  try {
    Add-Type -Name ConsoleHost -Namespace Win32 -MemberDefinition @'
[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
'@
    $console = [Win32.ConsoleHost]::GetConsoleWindow()
    if ($console -ne [IntPtr]::Zero) { [void][Win32.ConsoleHost]::ShowWindow($console, 0) }
  } catch {}
}

try {
  Add-Type -Name ShellApp -Namespace Win32 -MemberDefinition @'
[DllImport("shell32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
public static extern int SetCurrentProcessExplicitAppUserModelID(string AppID);
'@
  [void][Win32.ShellApp]::SetCurrentProcessExplicitAppUserModelID('OpenCode.Pets.Settings')
} catch {}

$homeDir = $env:USERPROFILE
$petdexDir = Join-Path $homeDir '.petdex'
$petsDir = Join-Path $petdexDir 'pets'
$configDir = Join-Path $petdexDir 'opencode-pets'
$configPath = Join-Path $configDir 'config.json'
$settingsPath = Join-Path $petdexDir 'windows-settings.json'
$customDir = Join-Path $petsDir 'custom'

$Defaults = [ordered]@{
  enabled = $true
  showCount = $true
  phrases = [ordered]@{
    start = @('Погнали.')
    thinking = @('Думаю…', 'Ещё немного…')
    tool = @('{action}')
    done = @('Готово.', 'Сделано.')
    error = @('Ошибка: {error}')
  }
}

$Palettes = @{
  dark = [ordered]@{
    Bg = '#17181b'; Card = '#212226'; Input = '#1a1b1e'; Text = '#f2f2f3'; Muted = '#9b9ba3'
    Accent = '#5b6cff'; AccentHover = '#7482ff'; Secondary = '#2a2b30'; SecondaryHover = '#35363c'
    Border = '#2e3035'; Bubble = '#0f1012'; BubbleText = '#ffffff'; Chip = '#1f2023'
    Success = '#7ee787'; Danger = '#ff7b72'
  }
  light = [ordered]@{
    Bg = '#f6f6f7'; Card = '#ffffff'; Input = '#fafafa'; Text = '#1f1f21'; Muted = '#6b6b70'
    Accent = '#4f63ff'; AccentHover = '#6676ff'; Secondary = '#e9e9ed'; SecondaryHover = '#dedee4'
    Border = '#e4e4e8'; Bubble = '#111214'; BubbleText = '#ffffff'; Chip = '#f1f1f3'
    Success = '#1a7f37'; Danger = '#cf222e'
  }
}

function Hex-Color($hex) {
  $h = $hex.TrimStart('#')
  return [System.Drawing.Color]::FromArgb(
    [Convert]::ToInt32($h.Substring(0, 2), 16),
    [Convert]::ToInt32($h.Substring(2, 2), 16),
    [Convert]::ToInt32($h.Substring(4, 2), 16)
  )
}

function Load-Palette($name) {
  if (-not $Palettes.ContainsKey($name)) { $name = 'dark' }
  $p = $Palettes[$name]
  $script:theme = $name
  $script:C_Bg = Hex-Color $p.Bg
  $script:C_Card = Hex-Color $p.Card
  $script:C_Input = Hex-Color $p.Input
  $script:C_Text = Hex-Color $p.Text
  $script:C_Muted = Hex-Color $p.Muted
  $script:C_Accent = Hex-Color $p.Accent
  $script:C_AccentHover = Hex-Color $p.AccentHover
  $script:C_Secondary = Hex-Color $p.Secondary
  $script:C_SecondaryHover = Hex-Color $p.SecondaryHover
  $script:C_Border = Hex-Color $p.Border
  $script:C_Bubble = Hex-Color $p.Bubble
  $script:C_BubbleText = Hex-Color $p.BubbleText
  $script:C_Chip = Hex-Color $p.Chip
  $script:C_Success = Hex-Color $p.Success
  $script:C_Danger = Hex-Color $p.Danger
}

function Read-JsonFile($path) {
  if (-not (Test-Path $path)) { return $null }
  try { return Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return $null }
}

function Get-PhraseList($cfg, $key) {
  $value = $null
  if ($cfg -and $cfg.phrases) {
    if ($cfg.phrases -is [System.Collections.IDictionary]) {
      $value = $cfg.phrases[$key]
    } elseif ($cfg.phrases.PSObject.Properties[$key]) {
      $value = $cfg.phrases.$key
    }
  }
  if (-not $value -or @($value).Count -eq 0) { $value = $Defaults.phrases[$key] }
  return @($value)
}

function Set-ActivePet($id) {
  if (-not $id) { return }
  New-Item -ItemType Directory -Force -Path $petdexDir | Out-Null
  $ws = Read-JsonFile $settingsPath
  $obj = [ordered]@{}
  if ($ws) {
    foreach ($p in $ws.PSObject.Properties) { $obj[$p.Name] = $p.Value }
  }
  if (-not $obj.Contains('always_on_top')) { $obj['always_on_top'] = $true }
  if (-not $obj.Contains('bubbles_enabled')) { $obj['bubbles_enabled'] = $true }
  if (-not $obj.Contains('focus_mode')) { $obj['focus_mode'] = $false }
  if (-not $obj.Contains('launch_at_login')) { $obj['launch_at_login'] = $false }
  if (-not $obj.Contains('scale_percent')) { $obj['scale_percent'] = 100 }
  $obj['active_pet'] = $id
  [IO.File]::WriteAllText($settingsPath, ($obj | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
}

function Restart-Petdex {
  Get-Process petdex-windows -ErrorAction SilentlyContinue | Stop-Process -Force
  Start-Sleep -Milliseconds 800
  $exe = Join-Path $env:LOCALAPPDATA 'Petdex\petdex-windows.exe'
  if (Test-Path $exe) {
    Start-Process $exe
    return $true
  }
  return $false
}

function Build-Atlas($path, $out) {
  $cellW = 192
  $cellH = 208
  $cols = 8
  $rows = 9
  $width = [int]($cellW * $cols)
  $height = [int]($cellH * $rows)
  $bmp = New-Object System.Drawing.Bitmap $width, $height
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  try {
    $g.Clear([System.Drawing.Color]::Transparent)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $src = [System.Drawing.Image]::FromFile($path)
    try {
      $scale = [Math]::Min($cellW / $src.Width, $cellH / $src.Height)
      $w = [int][Math]::Max(1, [Math]::Round($src.Width * $scale))
      $h = [int][Math]::Max(1, [Math]::Round($src.Height * $scale))
      $x = [int](($cellW - $w) / 2)
      $y = [int](($cellH - $h) / 2)
      for ($r = 0; $r -lt $rows; $r++) {
        for ($c = 0; $c -lt $cols; $c++) {
          $g.DrawImage($src, [int]($c * $cellW + $x), [int]($r * $cellH + $y), [int]$w, [int]$h)
        }
      }
    } finally { $src.Dispose() }
  } finally { $g.Dispose() }
  $bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
}

function New-RoundRegion($w, $h, $r) {
  $path = New-Object System.Drawing.Drawing2D.GraphicsPath
  $d = $r * 2
  $path.AddArc(0, 0, $d, $d, 180, 90)
  $path.AddArc($w - $d - 1, 0, $d, $d, 270, 90)
  $path.AddArc($w - $d - 1, $h - $d - 1, $d, $d, 0, 90)
  $path.AddArc(0, $h - $d - 1, $d, $d, 90, 90)
  $path.CloseFigure()
  $region = New-Object System.Drawing.Region $path
  $path.Dispose()
  return $region
}

function Clear-PetPreview {
  if ($script:previewTimer) {
    $script:previewTimer.Stop()
    $script:previewTimer.Dispose()
    $script:previewTimer = $null
  }
  if ($picPet) { $picPet.Image = $null }
  if ($script:previewFrame) { $script:previewFrame.Dispose(); $script:previewFrame = $null }
  if ($script:previewSheet) { $script:previewSheet.Dispose(); $script:previewSheet = $null }
}

function Update-PetPreview {
  if (-not $script:uiReady) { return }
  Clear-PetPreview
  $idx = $script:selectedPetIndex
  if ($idx -lt 0) { return }
  $id = $script:petIds[$idx]
  $sheetPath = Join-Path (Join-Path $petdexDir 'pets') "$id\spritesheet.webp"
  if (-not (Test-Path $sheetPath)) { return }
  $dwebp = Join-Path $root 'tools\dwebp.exe'
  if (-not (Test-Path $dwebp)) { return }

  $tempPng = Join-Path $env:TEMP ("opencode-pets-preview-" + [guid]::NewGuid().ToString('N') + ".png")
  & $dwebp -quiet $sheetPath -o $tempPng | Out-Null
  if (-not (Test-Path $tempPng)) { return }
  try {
    $img = [System.Drawing.Image]::FromFile($tempPng)
    $script:previewSheet = New-Object System.Drawing.Bitmap $img
    $img.Dispose()
  } catch {
    Remove-Item $tempPng -Force -ErrorAction SilentlyContinue
    return
  }
  Remove-Item $tempPng -Force -ErrorAction SilentlyContinue

  $cellW = [int]($script:previewSheet.Width / 8)
  $cellH = [int]($script:previewSheet.Height / 9)
  if ($cellW -le 0 -or $cellH -le 0) { return }

  $script:previewFrame = New-Object System.Drawing.Bitmap $cellW, $cellH
  $script:previewFrameIndex = 0
  $script:previewTimer = New-Object System.Windows.Forms.Timer
  $script:previewTimer.Interval = 160
  $script:previewTimer.Add_Tick({
    if (-not $script:previewSheet -or -not $script:previewFrame) { return }
    $g = [System.Drawing.Graphics]::FromImage($script:previewFrame)
    try {
      $g.Clear([System.Drawing.Color]::Transparent)
      $srcRect = [System.Drawing.Rectangle]::new(
        [int]($script:previewFrameIndex * $script:previewFrame.Width), 0,
        [int]$script:previewFrame.Width, [int]$script:previewFrame.Height
      )
      $dstRect = [System.Drawing.Rectangle]::new(0, 0, [int]$script:previewFrame.Width, [int]$script:previewFrame.Height)
      $g.DrawImage($script:previewSheet, $dstRect, $srcRect, [System.Drawing.GraphicsUnit]::Pixel)
    } finally { $g.Dispose() }
    $picPet.Image = $script:previewFrame
    $picPet.Invalidate()
    $script:previewFrameIndex = ($script:previewFrameIndex + 1) % 6
  })
  $script:previewTimer.Start()
}

function Set-PetPickerLabel($index) {
  if ($index -ge 0 -and $index -lt $petList.Items.Count) {
    $lblPetValue.Text = $petList.Items[$index].ToString()
  } else {
    $lblPetValue.Text = '—'
  }
}

function Select-PetIndex($index) {
  if ($index -lt 0 -or $index -ge $script:petIds.Count) { return }
  $script:selectedPetIndex = $index
  if ($petList.SelectedIndex -ne $index) { $petList.SelectedIndex = $index }
  Set-PetPickerLabel $index
  Update-PetPreview
}

function Toggle-PetList {
  $petList.Visible = -not $petList.Visible
  if ($petList.Visible) {
    $petList.BringToFront()
    $petList.Focus()
  }
}

function Preview-Phrase($text) {
  $first = @($text -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 1)
  if (-not $first) { $first = '' }
  $vars = @{
    action = 'Читаю main.py'
    file = 'main.py'
    tool = 'read'
    project = 'opencode-pets'
    count = '2'
    error = 'timeout'
  }
  return [regex]::Replace([string]$first, '\{(\w+)\}', { param($m) $vars[$m.Groups[1].Value] })
}

function New-Label($text, $x, $y, $w, $h = 20, $role = 'text') {
  $label = New-Object System.Windows.Forms.Label
  $label.Text = $text
  $label.Location = New-Object System.Drawing.Point $x, $y
  $label.Size = New-Object System.Drawing.Size $w, $h
  $label.Tag = $role
  $label.ForeColor = if ($role -eq 'muted') { $C_Muted } else { $C_Text }
  return $label
}

function New-Button($text, $x, $y, $w, $h, $primary = $false) {
  $button = New-Object System.Windows.Forms.Button
  $button.Text = $text
  $button.Location = New-Object System.Drawing.Point $x, $y
  $button.Size = New-Object System.Drawing.Size $w, $h
  $button.FlatStyle = 'Flat'
  $button.FlatAppearance.BorderSize = 0
  $button.UseVisualStyleBackColor = $false
  $button.Font = New-Object System.Drawing.Font 'Segoe UI Semibold', 9
  $button.Cursor = [System.Windows.Forms.Cursors]::Hand
  $button.TextAlign = 'MiddleCenter'
  $button.Tag = if ($primary) { 'primary' } else { 'secondary' }
  if ($primary) {
    $button.BackColor = $C_Accent
    $button.ForeColor = [System.Drawing.Color]::White
    $button.FlatAppearance.MouseOverBackColor = $C_AccentHover
    $button.FlatAppearance.MouseDownBackColor = $C_AccentHover
  } else {
    $button.BackColor = $C_Secondary
    $button.ForeColor = $C_Text
    $button.FlatAppearance.MouseOverBackColor = $C_SecondaryHover
    $button.FlatAppearance.MouseDownBackColor = $C_SecondaryHover
  }
  $button.Region = New-RoundRegion $w $h 10
  return $button
}

function New-TextInput($multiline = $false) {
  $input = New-Object System.Windows.Forms.TextBox
  $input.BackColor = $C_Input
  $input.ForeColor = $C_Text
  $input.BorderStyle = 'FixedSingle'
  $input.Font = New-Object System.Drawing.Font 'Segoe UI', 9
  $input.Tag = 'input'
  if ($multiline) {
    $input.Multiline = $true
    $input.ScrollBars = 'Vertical'
    $input.AcceptsReturn = $true
  }
  return $input
}

function New-Card($title, $x, $y, $w, $h) {
  $card = New-Object System.Windows.Forms.Panel
  $card.Location = New-Object System.Drawing.Point $x, $y
  $card.Size = New-Object System.Drawing.Size $w, $h
  $card.BackColor = $C_Card
  $card.Tag = 'card'
  $card.Region = New-RoundRegion $w $h 14
  $card.Add_Paint({
    param($s, $e)
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = 28
    $path.AddArc(0, 0, $d, $d, 180, 90)
    $path.AddArc($s.Width - $d - 1, 0, $d, $d, 270, 90)
    $path.AddArc($s.Width - $d - 1, $s.Height - $d - 1, $d, $d, 0, 90)
    $path.AddArc(0, $s.Height - $d - 1, $d, $d, 90, 90)
    $path.CloseFigure()
    $pen = New-Object System.Drawing.Pen $C_Border, 1
    $e.Graphics.DrawPath($pen, $path)
    $pen.Dispose()
    $path.Dispose()
  })
  $titleLabel = New-Label $title 16 14 ($w - 32) 22
  $titleLabel.Font = New-Object System.Drawing.Font 'Segoe UI Semibold', 9
  $card.Controls.Add($titleLabel)
  return $card
}

function New-Chip($text, $x, $y) {
  $chipW = [Math]::Max(44, ($text.Length * 7 + 18))
  $chip = New-Object System.Windows.Forms.Panel
  $chip.Location = New-Object System.Drawing.Point $x, $y
  $chip.Size = New-Object System.Drawing.Size $chipW, 24
  $chip.BackColor = $C_Chip
  $chip.Tag = @{ role = 'chip' }
  $chip.Region = New-RoundRegion $chipW 24 8
  $chip.Add_Paint({
    param($s, $e)
    $e.Graphics.SmoothingMode = 'AntiAlias'
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = 16
    $path.AddArc(0, 0, $d, $d, 180, 90)
    $path.AddArc($s.Width - $d - 1, 0, $d, $d, 270, 90)
    $path.AddArc($s.Width - $d - 1, $s.Height - $d - 1, $d, $d, 0, 90)
    $path.AddArc(0, $s.Height - $d - 1, $d, $d, 90, 90)
    $path.CloseFigure()
    $brush = New-Object System.Drawing.SolidBrush $C_Chip
    $e.Graphics.FillPath($brush, $path)
    $brush.Dispose()
    $pen = New-Object System.Drawing.Pen $C_Border, 1
    $e.Graphics.DrawPath($pen, $path)
    $pen.Dispose()
    $path.Dispose()
  })
  $label = New-Label $text 0 3 $chipW 18 'muted'
  $label.TextAlign = 'MiddleCenter'
  $label.Font = New-Object System.Drawing.Font 'Segoe UI', 8
  $label.BackColor = $C_Chip
  $chip.Controls.Add($label)
  return $chip
}

function New-Bubble($x, $y, $w, $h) {
  $bubble = New-Object System.Windows.Forms.Panel
  $bubble.Location = New-Object System.Drawing.Point $x, $y
  $bubble.Size = New-Object System.Drawing.Size $w, $h
  $bubble.BackColor = $C_Bubble
  $bubble.Tag = @{ role = 'bubble' }
  $bubble.Region = New-RoundRegion $w $h 12
  $bubble.Add_Paint({
    param($s, $e)
    $e.Graphics.SmoothingMode = 'AntiAlias'
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = 24
    $path.AddArc(0, 0, $d, $d, 180, 90)
    $path.AddArc($s.Width - $d - 1, 0, $d, $d, 270, 90)
    $path.AddArc($s.Width - $d - 1, $s.Height - $d - 1, $d, $d, 0, 90)
    $path.AddArc(0, $s.Height - $d - 1, $d, $d, 90, 90)
    $path.CloseFigure()
    $brush = New-Object System.Drawing.SolidBrush $C_Bubble
    $e.Graphics.FillPath($brush, $path)
    $brush.Dispose()
    $path.Dispose()
  })
  $label = New-Label '' 12 6 ($w - 24) ($h - 12) 'bubbleText'
  $label.AutoEllipsis = $true
  $label.TextAlign = 'MiddleLeft'
  $label.Font = New-Object System.Drawing.Font 'Segoe UI', 8
  $bubble.Controls.Add($label)
  return @{ Panel = $bubble; Label = $label }
}

function New-Toggle($checked, $x, $y) {
  $toggle = New-Object System.Windows.Forms.Panel
  $toggle.Location = New-Object System.Drawing.Point $x, $y
  $toggle.Size = New-Object System.Drawing.Size 38, 20
  $toggle.Cursor = [System.Windows.Forms.Cursors]::Hand
  $toggle.Tag = @{ role = 'toggle'; checked = $checked }
  $toggle.Add_Paint({
    param($s, $e)
    $state = $s.Tag
    $track = if ($state.checked) { $C_Accent } else { $C_Secondary }
    $e.Graphics.SmoothingMode = 'AntiAlias'
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $path.AddArc(0, 0, 20, 20, 90, 180)
    $path.AddArc(18, 0, 20, 20, 270, 180)
    $path.CloseFigure()
    $brush = New-Object System.Drawing.SolidBrush $track
    $e.Graphics.FillPath($brush, $path)
    $brush.Dispose()
    $path.Dispose()
    $knobX = if ($state.checked) { 20 } else { 2 }
    $knob = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::White)
    $e.Graphics.FillEllipse($knob, $knobX, 2, 16, 16)
    $knob.Dispose()
  })
  $toggle.Add_Click({
    param($sender, $e)
    $sender.Tag.checked = -not $sender.Tag.checked
    $sender.Invalidate()
  })
  return $toggle
}

function New-Dot($color, $x, $y) {
  $dot = New-Object System.Windows.Forms.Panel
  $dot.Location = New-Object System.Drawing.Point $x, $y
  $dot.Size = New-Object System.Drawing.Size 10, 10
  $dot.BackColor = $color
  $dot.Tag = @{ role = 'dot' }
  $dot.Region = New-RoundRegion 10 10 5
  return $dot
}

function Apply-ControlTheme($control) {
  $tag = $control.Tag
  if ($tag -is [System.Collections.IDictionary]) {
    switch ($tag.role) {
      'toggle' { $control.Invalidate() }
      'chip' {
        $control.BackColor = $C_Chip
        foreach ($child in $control.Controls) { $child.BackColor = $C_Chip }
        $control.Invalidate()
      }
      'bubble' { $control.Invalidate() }
    }
  } elseif ($tag -is [string]) {
    switch ($tag) {
      'card' { $control.BackColor = $C_Card }
      'input' { $control.BackColor = $C_Input; $control.ForeColor = $C_Text }
      'title' { $control.ForeColor = $C_Text }
      'text' { $control.ForeColor = $C_Text }
      'muted' { $control.ForeColor = $C_Muted }
      'bubbleText' { $control.ForeColor = $C_BubbleText }
      'divider' { $control.BackColor = $C_Border }
      'primary' {
        $control.BackColor = $C_Accent
        $control.ForeColor = [System.Drawing.Color]::White
        $control.FlatAppearance.MouseOverBackColor = $C_AccentHover
        $control.FlatAppearance.MouseDownBackColor = $C_AccentHover
      }
      'secondary' {
        $control.BackColor = $C_Secondary
        $control.ForeColor = $C_Text
        $control.FlatAppearance.MouseOverBackColor = $C_SecondaryHover
        $control.FlatAppearance.MouseDownBackColor = $C_SecondaryHover
      }
    }
  }
  if ($control -is [System.Windows.Forms.TextBox] -or $control -is [System.Windows.Forms.ListBox]) {
    $control.BackColor = $C_Input
    $control.ForeColor = $C_Text
  }
  foreach ($child in $control.Controls) { Apply-ControlTheme $child }
}

function Apply-Theme {
  if (-not $form) { return }
  $form.BackColor = $C_Bg
  $form.ForeColor = $C_Text
  Apply-ControlTheme $form
  $dark = if ($script:theme -eq 'dark') { 1 } else { 0 }
  try {
    $result = [Win32.Dwm]::DwmSetWindowAttribute($form.Handle, 20, [ref]$dark, 4)
    if ($result -ne 0) { [void][Win32.Dwm]::DwmSetWindowAttribute($form.Handle, 19, [ref]$dark, 4) }
  } catch {}
  if ($btnTheme) {
    $btnTheme.Text = if ($script:theme -eq 'dark') { '◐  Тема: тёмная' } else { '◐  Тема: светлая' }
  }
  $form.Invalidate($true)
}

$cfg = Read-JsonFile $configPath
$phrases = [ordered]@{}
foreach ($k in 'start', 'thinking', 'tool', 'done', 'error') { $phrases[$k] = Get-PhraseList $cfg $k }

$theme = 'dark'
if ($cfg -and $cfg.theme -in 'dark', 'light') { $theme = $cfg.theme }
Load-Palette $theme

$instanceMutex = $null
$alreadyRunning = $false
try {
  $instanceMutex = [System.Threading.Mutex]::OpenExisting('OpenCode.Pets.Settings.Instance')
  $alreadyRunning = $true
} catch {
  $inner = $_.Exception
  while ($inner.InnerException) { $inner = $inner.InnerException }
  if ($inner -is [System.Threading.WaitHandleCannotBeOpenedException]) {
    $instanceMutex = New-Object System.Threading.Mutex -ArgumentList $true, 'OpenCode.Pets.Settings.Instance'
  } else {
    $alreadyRunning = $true
    $instanceMutex = $null
  }
}

if ($alreadyRunning) {
  try {
    $activateSignal = [System.Threading.EventWaitHandle]::OpenExisting('OpenCode.Pets.Settings.Activate')
    [void]$activateSignal.Set()
    $activateSignal.Dispose()
  } catch {}
  if ($instanceMutex) { $instanceMutex.Dispose() }
  exit
}
$script:instanceMutex = $instanceMutex
try {
  $script:activateEvent = New-Object System.Threading.EventWaitHandle -ArgumentList $false, ([System.Threading.EventResetMode]::AutoReset), 'OpenCode.Pets.Settings.Activate'
} catch { $script:activateEvent = $null }

$form = New-Object System.Windows.Forms.Form
$form.Text = 'OpenCode Pets — настройки'
$form.Size = New-Object System.Drawing.Size 1040, 850
$form.MinimumSize = New-Object System.Drawing.Size 1040, 850
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'Sizable'
$form.MaximizeBox = $true
$form.BackColor = $C_Bg
$form.ForeColor = $C_Text
$form.Font = New-Object System.Drawing.Font 'Segoe UI', 9
$form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None
$form.ShowInTaskbar = $true
$iconPath = Join-Path $env:LOCALAPPDATA 'Petdex\petdex.ico'
if (Test-Path $iconPath) { try { $form.Icon = New-Object System.Drawing.Icon $iconPath } catch {} }

$cardPet = New-Card 'ПИТОМЕЦ' 16 16 340 390
$form.Controls.Add($cardPet)

$previewBox = New-Object System.Windows.Forms.Panel
$previewBox.Location = New-Object System.Drawing.Point 16, 42
$previewBox.Size = New-Object System.Drawing.Size 180, 186
$previewBox.BackColor = $C_Input
$previewBox.Tag = 'input'
$previewBox.Region = New-RoundRegion 180 186 14
$previewBox.Add_Paint({
  param($s, $e)
  $pen = New-Object System.Drawing.Pen $C_Border, 1
  $e.Graphics.DrawRectangle($pen, 0, 0, ($s.Width - 1), ($s.Height - 1))
  $pen.Dispose()
})
$cardPet.Controls.Add($previewBox)

$picPet = New-Object System.Windows.Forms.PictureBox
$picPet.Location = New-Object System.Drawing.Point 4, 4
$picPet.Size = New-Object System.Drawing.Size 172, 178
$picPet.BackColor = $C_Input
$picPet.SizeMode = 'Zoom'
$picPet.Tag = 'input'
$previewBox.Controls.Add($picPet)

$cardPet.Controls.Add((New-Label 'Активный' 16 242 308 18 'muted'))

$petPicker = New-Object System.Windows.Forms.Panel
$petPicker.Location = New-Object System.Drawing.Point 16, 264
$petPicker.Size = New-Object System.Drawing.Size 308, 32
$petPicker.BackColor = $C_Input
$petPicker.Tag = 'input'
$petPicker.Cursor = [System.Windows.Forms.Cursors]::Hand
$petPicker.Region = New-RoundRegion 308 32 10
$petPicker.Add_Paint({
  param($s, $e)
  $pen = New-Object System.Drawing.Pen $C_Border, 1
  $e.Graphics.DrawRectangle($pen, 0, 0, ($s.Width - 1), ($s.Height - 1))
  $pen.Dispose()
})
$cardPet.Controls.Add($petPicker)

$lblPetValue = New-Label '—' 10 6 270 20 'text'
$lblPetValue.Cursor = [System.Windows.Forms.Cursors]::Hand
$petPicker.Controls.Add($lblPetValue)

$lblChevron = New-Label '▾' 282 3 20 24 'muted'
$lblChevron.Font = New-Object System.Drawing.Font 'Segoe UI', 11
$lblChevron.TextAlign = 'MiddleCenter'
$lblChevron.Cursor = [System.Windows.Forms.Cursors]::Hand
$petPicker.Controls.Add($lblChevron)

$petList = New-Object System.Windows.Forms.ListBox
$petList.Location = New-Object System.Drawing.Point 32, 320
$petList.Size = New-Object System.Drawing.Size 308, 226
$petList.BackColor = $C_Input
$petList.ForeColor = $C_Text
$petList.BorderStyle = 'FixedSingle'
$petList.Font = New-Object System.Drawing.Font 'Segoe UI', 9
$petList.IntegralHeight = $false
$petList.Visible = $false
$petList.Tag = 'input'
$form.Controls.Add($petList)

$petPicker.Add_Click({ Toggle-PetList })
$lblPetValue.Add_Click({ Toggle-PetList })
$lblChevron.Add_Click({ Toggle-PetList })
$petList.Add_Click({
  if ($petList.SelectedIndex -ge 0) {
    Select-PetIndex $petList.SelectedIndex
    $petList.Visible = $false
  }
})
$petList.Add_KeyDown({
  param($sender, $e)
  if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter -and $petList.SelectedIndex -ge 0) {
    Select-PetIndex $petList.SelectedIndex
    $petList.Visible = $false
  }
})
$petList.Add_Leave({ $petList.Visible = $false })

$btnApplyPet = New-Button 'Применить' 16 308 146 34 $true
$cardPet.Controls.Add($btnApplyPet)

$btnRestart = New-Button '⟳  Petdex' 170 308 154 34
$cardPet.Controls.Add($btnRestart)

$lblPetStatus = New-Label '' 16 352 308 20 'muted'
$cardPet.Controls.Add($lblPetStatus)

$cardAvatar = New-Card 'СВОЙ АВАТАР (PNG)' 16 414 340 316
$form.Controls.Add($cardAvatar)

$dropZone = New-Object System.Windows.Forms.Panel
$dropZone.Location = New-Object System.Drawing.Point 16, 42
$dropZone.Size = New-Object System.Drawing.Size 308, 96
$dropZone.BackColor = $C_Input
$dropZone.Tag = 'input'
$dropZone.AllowDrop = $true
$dropZone.Region = New-RoundRegion 308 96 12
$dropZone.Add_Paint({
  param($s, $e)
  $path = New-Object System.Drawing.Drawing2D.GraphicsPath
  $d = 24
  $path.AddArc(0, 0, $d, $d, 180, 90)
  $path.AddArc($s.Width - $d - 1, 0, $d, $d, 270, 90)
  $path.AddArc($s.Width - $d - 1, $s.Height - $d - 1, $d, $d, 0, 90)
  $path.AddArc(0, $s.Height - $d - 1, $d, $d, 90, 90)
  $path.CloseFigure()
  $pen = New-Object System.Drawing.Pen $C_Border, 1
  $pen.DashStyle = 'Dash'
  $e.Graphics.DrawPath($pen, $path)
  $pen.Dispose()
  $path.Dispose()
})
$cardAvatar.Controls.Add($dropZone)

$dropIcon = New-Label '▧' 138 14 32 28 'muted'
$dropIcon.Font = New-Object System.Drawing.Font 'Segoe UI', 18
$dropIcon.TextAlign = 'MiddleCenter'
$dropZone.Controls.Add($dropIcon)

$dropText = New-Label "Перетащите PNG сюда`nили нажмите «Обзор»" 38 44 232 36 'muted'
$dropText.TextAlign = 'MiddleCenter'
$dropZone.Controls.Add($dropText)

$picCustom = New-Object System.Windows.Forms.PictureBox
$picCustom.Location = New-Object System.Drawing.Point 6, 6
$picCustom.Size = New-Object System.Drawing.Size 296, 84
$picCustom.BackColor = $C_Input
$picCustom.SizeMode = 'Zoom'
$picCustom.Visible = $false
$picCustom.Tag = 'input'
$dropZone.Controls.Add($picCustom)

$cardAvatar.Controls.Add((New-Label 'Имя аватара' 16 148 120 18 'muted'))
$txtName = New-TextInput
$txtName.Location = New-Object System.Drawing.Point 16, 168
$txtName.Size = New-Object System.Drawing.Size 210, 30
$cardAvatar.Controls.Add($txtName)

$btnBrowse = New-Button 'Обзор...' 232 168 92 30
$cardAvatar.Controls.Add($btnBrowse)

$txtPng = New-TextInput
$txtPng.Location = New-Object System.Drawing.Point 16, 204
$txtPng.Size = New-Object System.Drawing.Size 1, 1
$txtPng.Visible = $false
$cardAvatar.Controls.Add($txtPng)

$btnApply = New-Button 'Применить PNG' 16 204 308 34 $true
$cardAvatar.Controls.Add($btnApply)

$hint = New-Label 'Вписывается в клетку 192×208, без анимации. Атлас 8×9 конвертер соберёт сам.' 16 248 308 40 'muted'
$cardAvatar.Controls.Add($hint)

$lblAvatarStatus = New-Label '' 16 292 308 20 'muted'
$cardAvatar.Controls.Add($lblAvatarStatus)

$cardPhrases = New-Card 'Реплики' 372 16 636 714
$form.Controls.Add($cardPhrases)
$cardPhrases.Controls[0].Font = New-Object System.Drawing.Font 'Segoe UI Semibold', 12
$cardPhrases.Controls[0].Width = 220

$lblEnabled = New-Label 'Реплики' 330 16 64 20 'muted'
$lblEnabled.Cursor = [System.Windows.Forms.Cursors]::Hand
$cardPhrases.Controls.Add($lblEnabled)

$tglEnabled = New-Toggle ($cfg -eq $null -or $cfg.enabled -ne $false) 398 16
$cardPhrases.Controls.Add($tglEnabled)
$lblEnabled.Add_Click({
  $tglEnabled.Tag.checked = -not $tglEnabled.Tag.checked
  $tglEnabled.Invalidate()
})

$lblCount = New-Label 'Счётчик агентов' 448 16 120 20 'muted'
$lblCount.Cursor = [System.Windows.Forms.Cursors]::Hand
$cardPhrases.Controls.Add($lblCount)

$tglCount = New-Toggle ($cfg -eq $null -or $cfg.showCount -ne $false) 572 16
$cardPhrases.Controls.Add($tglCount)
$lblCount.Add_Click({
  $tglCount.Tag.checked = -not $tglCount.Tag.checked
  $tglCount.Invalidate()
})
$lblEnabled.BringToFront()
$tglEnabled.BringToFront()
$lblCount.BringToFront()
$tglCount.BringToFront()

$chipTexts = '{action}', '{file}', '{tool}', '{project}', '{count}', '{error}'
$chipX = 16
foreach ($ct in $chipTexts) {
  $chip = New-Chip $ct $chipX 46
  $cardPhrases.Controls.Add($chip)
  $chipX += $chip.Width + 6
}

$cardPhrases.Controls.Add((New-Label 'Питомец выбирает случайный вариант. «+» добавляет ещё один, справа — вид облачка.' 16 78 600 18 'muted'))

$phraseLabels = [ordered]@{ start = 'Старт'; thinking = 'Думает'; tool = 'Инструмент'; done = 'Готово'; error = 'Ошибка' }
$dotColors = [ordered]@{
  start = [System.Drawing.Color]::FromArgb(34, 197, 94)
  thinking = [System.Drawing.Color]::FromArgb(245, 158, 11)
  tool = [System.Drawing.Color]::FromArgb(59, 130, 246)
  done = [System.Drawing.Color]::FromArgb(20, 184, 166)
  error = [System.Drawing.Color]::FromArgb(239, 68, 68)
}

$script:rebuildingPhrases = $false
$script:phraseVariants = [ordered]@{}
foreach ($k in 'start', 'thinking', 'tool', 'done', 'error') {
  $list = @($phrases[$k] | ForEach-Object { [string]$_ })
  if ($list.Count -eq 0) { $list = @('') }
  $script:phraseVariants[$k] = $list
}

$phrasesScroll = New-Object System.Windows.Forms.Panel
$phrasesScroll.Location = New-Object System.Drawing.Point 16, 108
$phrasesScroll.Size = New-Object System.Drawing.Size 604, 590
$phrasesScroll.BackColor = $C_Card
$phrasesScroll.AutoScroll = $true
$phrasesScroll.Tag = 'card'
$cardPhrases.Controls.Add($phrasesScroll)

$phrasesStack = New-Object System.Windows.Forms.FlowLayoutPanel
$phrasesStack.Location = New-Object System.Drawing.Point 0, 0
$phrasesStack.Size = New-Object System.Drawing.Size 580, 200
$phrasesStack.FlowDirection = 'TopDown'
$phrasesStack.WrapContents = $false
$phrasesStack.AutoSize = $false
$phrasesStack.BackColor = $C_Card
$phrasesStack.Tag = 'card'
$phrasesScroll.Controls.Add($phrasesStack)

function Add-PhraseVariant($key) {
  $script:phraseVariants[$key] = @($script:phraseVariants[$key]) + ''
  Rebuild-Phrases
}

function Remove-PhraseVariant($key, $index) {
  $list = @($script:phraseVariants[$key])
  if ($list.Count -le 1) { return }
  $next = @()
  for ($i = 0; $i -lt $list.Count; $i++) {
    if ($i -ne $index) { $next += $list[$i] }
  }
  $script:phraseVariants[$key] = $next
  Rebuild-Phrases
}

function Rebuild-Phrases {
  $script:rebuildingPhrases = $true
  try {
  foreach ($control in @($phrasesStack.Controls)) { $control.Dispose() }
  $phrasesStack.Controls.Clear()
  $totalHeight = 0
  foreach ($k in 'start', 'thinking', 'tool', 'done', 'error') {
    $variants = @($script:phraseVariants[$k])
    if ($variants.Count -eq 0) { $variants = @('') }
    $groupHeight = 28 + $variants.Count * 50 + 8
    $group = New-Object System.Windows.Forms.Panel
    $group.Location = New-Object System.Drawing.Point 0, $totalHeight
    $group.Size = New-Object System.Drawing.Size 580, $groupHeight
    $group.BackColor = $C_Card
    $group.Tag = 'card'
    $group.Controls.Add((New-Dot $dotColors[$k] 0 2))
    $group.Controls.Add((New-Label $phraseLabels[$k] 18 0 90 20 'text'))
    for ($i = 0; $i -lt $variants.Count; $i++) {
      $rowY = 28 + $i * 50
      $key = $k
      $index = $i
      $tb = New-TextInput
      $tb.Location = New-Object System.Drawing.Point 88, $rowY
      $tb.Size = New-Object System.Drawing.Size 240, 30
      $tb.Text = [string]$variants[$i]
      $group.Controls.Add($tb)
      $bubble = New-Bubble 392 $rowY 180 42
      $group.Controls.Add($bubble.Panel)
      $bubble.Label.Text = Preview-Phrase $tb.Text
      $tb.Add_TextChanged({
        if ($script:rebuildingPhrases) { return }
        $total = @($script:phraseVariants[$key]).Count
        if ($script:phraseVariants[$key] -and $index -lt $total) {
          $script:phraseVariants[$key][$index] = $tb.Text
          $bubble.Label.Text = Preview-Phrase $tb.Text
        }
      }.GetNewClosure())
      $plus = New-Button '+' 334 ($rowY + 3) 24 24
      $plus.Font = New-Object System.Drawing.Font 'Segoe UI', 11
      $plus.Add_Click({ Add-PhraseVariant $key }.GetNewClosure())
      $group.Controls.Add($plus)
      if ($variants.Count -gt 1) {
        $minus = New-Button '×' 362 ($rowY + 3) 24 24
        $minus.Font = New-Object System.Drawing.Font 'Segoe UI', 11
        $minus.Add_Click({ Remove-PhraseVariant $key $index }.GetNewClosure())
        $group.Controls.Add($minus)
      }
    }
    $phrasesStack.Controls.Add($group)
    $totalHeight += $groupHeight + 6
  }
  $stackHeight = [int][Math]::Max(200, $totalHeight)
  $phrasesStack.Size = [System.Drawing.Size]::new(580, $stackHeight)
  } finally {
    $script:rebuildingPhrases = $false
  }
}
Rebuild-Phrases

$bottomBar = New-Object System.Windows.Forms.Panel
$bottomBar.Location = New-Object System.Drawing.Point 16, 744
$bottomBar.Size = New-Object System.Drawing.Size 1008, 40
$bottomBar.BackColor = $C_Card
$bottomBar.Tag = 'card'
$bottomBar.Region = New-RoundRegion 1008 40 12
$form.Controls.Add($bottomBar)

$btnFolder = New-Button '▤  Папка питомцев' 12 4 150 32
$bottomBar.Controls.Add($btnFolder)

$btnTest = New-Button 'Тест облачка' 170 4 130 32
$bottomBar.Controls.Add($btnTest)

$btnPetdexMenu = New-Button 'Меню Petdex' 308 4 140 32
$bottomBar.Controls.Add($btnPetdexMenu)

$btnTheme = New-Button '◐  Тема: тёмная' 456 4 150 32
$bottomBar.Controls.Add($btnTheme)

$lblSaved = New-Label '' 614 4 168 32 'muted'
$lblSaved.TextAlign = 'MiddleLeft'
$lblSaved.AutoEllipsis = $true
$bottomBar.Controls.Add($lblSaved)

$btnClose = New-Button 'Закрыть' 790 4 90 32
$bottomBar.Controls.Add($btnClose)

$btnSave = New-Button 'Сохранить' 888 4 108 32 $true
$bottomBar.Controls.Add($btnSave)

$script:petIds = @()
if (Test-Path $petsDir) {
  foreach ($d in Get-ChildItem $petsDir -Directory | Sort-Object Name) {
    if ($d.Name -eq 'custom') { continue }
    $label = $d.Name
    foreach ($metaName in 'pet.json', 'metadata.json') {
      $metaPath = Join-Path $d.FullName $metaName
      if (Test-Path $metaPath) {
        try {
          $meta = Get-Content $metaPath -Raw -Encoding UTF8 | ConvertFrom-Json
          if ($meta.displayName) { $label = "$($meta.displayName)  [$($d.Name)]"; break }
          if ($meta.name) { $label = "$($meta.name)  [$($d.Name)]"; break }
        } catch {}
      }
    }
    $script:petIds += $d.Name
    [void]$petList.Items.Add($label)
  }
}
$customAtlas = Join-Path $customDir 'spritesheet.webp'
if (Test-Path $customAtlas) {
  $customName = 'Свой PNG'
  try {
    $customMeta = Get-Content (Join-Path $customDir 'pet.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($customMeta.displayName) { $customName = $customMeta.displayName }
  } catch {}
  $script:petIds += 'custom'
  [void]$petList.Items.Add("$customName  [custom]")
}

$ws = Read-JsonFile $settingsPath
$active = 'dario'
if ($ws -and $ws.active_pet) { $active = $ws.active_pet }
$activeIndex = [array]::IndexOf($script:petIds, $active)
if ($activeIndex -ge 0) { $script:selectedPetIndex = $activeIndex }
elseif ($script:petIds.Count -gt 0) { $script:selectedPetIndex = 0 }
if ($script:selectedPetIndex -ge 0) { $petList.SelectedIndex = $script:selectedPetIndex }
Set-PetPickerLabel $script:selectedPetIndex
$script:initialActive = if ($script:selectedPetIndex -ge 0) { $script:petIds[$script:selectedPetIndex] } else { $active }

function Set-CustomPreview($path) {
  try {
    $src = [System.Drawing.Image]::FromFile($path)
    $copy = New-Object System.Drawing.Bitmap $src
    $src.Dispose()
    if ($picCustom.Image) { $picCustom.Image.Dispose() }
    $picCustom.Image = $copy
    $picCustom.Visible = $true
    $dropIcon.Visible = $false
    $dropText.Visible = $false
    $txtPng.Text = $path
    return $true
  } catch { return $false }
}

if ($cfg -and $cfg.avatar -and (Test-Path $cfg.avatar)) { Set-CustomPreview $cfg.avatar }
if (Test-Path (Join-Path $customDir 'pet.json')) {
  try {
    $customMeta = Get-Content (Join-Path $customDir 'pet.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($customMeta.displayName) { $txtName.Text = $customMeta.displayName }
  } catch {}
}

$dropZone.Add_DragEnter({
  param($sender, $e)
  if ($e.Data.GetDataPresent([System.Windows.Forms.DataFormats]::FileDrop)) {
    $e.Effect = [System.Windows.Forms.DragDropEffects]::Copy
  } else {
    $e.Effect = [System.Windows.Forms.DragDropEffects]::None
  }
})
$dropZone.Add_DragDrop({
  param($sender, $e)
  $files = $e.Data.GetData([System.Windows.Forms.DataFormats]::FileDrop)
  if ($files -and $files.Count -gt 0) { [void](Set-CustomPreview $files[0]) }
})

$btnBrowse.Add_Click({
  $dlg = New-Object System.Windows.Forms.OpenFileDialog
  $dlg.Filter = 'PNG|*.png|Картинки|*.png;*.jpg;*.jpeg;*.bmp;*.gif'
  if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
    if (Set-CustomPreview $dlg.FileName) {
      $lblAvatarStatus.Text = 'Превью загружено.'
      $lblAvatarStatus.ForeColor = $C_Muted
    } else {
      [System.Windows.Forms.MessageBox]::Show('Не удалось открыть картинку.')
    }
  }
})

$btnApplyPet.Add_Click({
  if ($script:selectedPetIndex -lt 0) { return }
  Set-ActivePet $script:petIds[$script:selectedPetIndex]
  $ok = Restart-Petdex
  $script:initialActive = $script:petIds[$script:selectedPetIndex]
  if ($ok) {
    $lblPetStatus.Text = "Питомец применён: $($petList.Items[$script:selectedPetIndex])"
    $lblPetStatus.ForeColor = $C_Success
  } else {
    $lblPetStatus.Text = 'Petdex не найден в AppData\Local\Petdex.'
    $lblPetStatus.ForeColor = $C_Danger
  }
})

$btnRestart.Add_Click({
  $ok = Restart-Petdex
  if ($ok) {
    $lblPetStatus.Text = 'Petdex перезапущен.'
    $lblPetStatus.ForeColor = $C_Success
  } else {
    $lblPetStatus.Text = 'Petdex не найден в AppData\Local\Petdex.'
    $lblPetStatus.ForeColor = $C_Danger
  }
})

$btnApply.Add_Click({
  $path = $txtPng.Text.Trim()
  if (-not (Test-Path $path)) {
    [System.Windows.Forms.MessageBox]::Show('Сначала выберите PNG.')
    return
  }
  try {
    New-Item -ItemType Directory -Force -Path $customDir | Out-Null
    $tempAtlas = Join-Path $env:TEMP ("opencode-pets-" + [guid]::NewGuid().ToString('N') + ".png")
    $outAtlas = Join-Path $customDir 'spritesheet.webp'
    Build-Atlas $path $tempAtlas
    Remove-Item $outAtlas -Force -ErrorAction SilentlyContinue
    $cwebp = Join-Path $root 'tools\cwebp.exe'
    if (Test-Path $cwebp) {
      & $cwebp -quiet -lossless -q 100 -alpha_q 100 -o $outAtlas $tempAtlas
      if ($LASTEXITCODE -ne 0) { throw "cwebp вернул код $LASTEXITCODE" }
    } elseif (Get-Command ffmpeg -ErrorAction SilentlyContinue) {
      & ffmpeg -hide_banner -loglevel error -y -i $tempAtlas -c:v libwebp -lossless 1 -pix_fmt yuva420p $outAtlas
      if ($LASTEXITCODE -ne 0) { throw "ffmpeg вернул код $LASTEXITCODE" }
    } else {
      throw 'Не найден конвертер WebP: положите cwebp.exe в tools\cwebp.exe.'
    }
    Remove-Item $tempAtlas -Force -ErrorAction SilentlyContinue

    $name = $txtName.Text.Trim()
    if (-not $name) { $name = 'Мой питомец' }
    $petJson = [ordered]@{
      id = 'custom'; name = $name; displayName = $name
      description = 'Custom PNG avatar'; spritesheetPath = 'spritesheet.webp'
    }
    [IO.File]::WriteAllText((Join-Path $customDir 'pet.json'), ($petJson | ConvertTo-Json), [Text.UTF8Encoding]::new($false))

    $idx = $script:petIds.IndexOf('custom')
    if ($idx -lt 0) {
      $script:petIds += 'custom'
      [void]$petList.Items.Add("$name  [custom]")
      $idx = $script:petIds.Count - 1
    } else {
      $petList.Items[$idx] = "$name  [custom]"
    }
    Select-PetIndex $idx
    Set-ActivePet 'custom'
    $ok = Restart-Petdex
    $script:initialActive = 'custom'
    if ($ok) {
      $lblAvatarStatus.Text = 'PNG применён, Petdex перезапущен.'
      $lblAvatarStatus.ForeColor = $C_Success
    } else {
      $lblAvatarStatus.Text = 'PNG применён. Petdex не найден, запусти вручную.'
      $lblAvatarStatus.ForeColor = $C_Danger
    }
  } catch {
    [System.Windows.Forms.MessageBox]::Show("Ошибка: $($_.Exception.Message)")
  }
})

$btnSave.Add_Click({
  New-Item -ItemType Directory -Force -Path $configDir | Out-Null
  $ph = [ordered]@{}
  foreach ($k in 'start', 'thinking', 'tool', 'done', 'error') {
    $lines = @($script:phraseVariants[$k] | ForEach-Object { [string]$_ } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if ($lines.Count -gt 0) { $ph[$k] = $lines } else { $ph[$k] = @($Defaults.phrases[$k]) }
  }
  $out = [ordered]@{
    enabled = [bool]$tglEnabled.Tag.checked
    showCount = [bool]$tglCount.Tag.checked
    theme = $script:theme
    avatar = $txtPng.Text.Trim()
    phrases = $ph
  }
  [IO.File]::WriteAllText($configPath, ($out | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))

  if ($script:selectedPetIndex -ge 0) {
    $selected = $script:petIds[$script:selectedPetIndex]
    Set-ActivePet $selected
    if ($selected -ne $script:initialActive) {
      $ok = Restart-Petdex
      $script:initialActive = $selected
      if ($ok) {
        $lblSaved.Text = "Сохранено. Питомец сменён на $($petList.Items[$script:selectedPetIndex])."
        $lblSaved.ForeColor = $C_Success
      } else {
        $lblSaved.Text = 'Сохранено, но Petdex не найден.'
        $lblSaved.ForeColor = $C_Danger
      }
    } else {
      $lblSaved.Text = 'Сохранено ' + (Get-Date -Format 'HH:mm:ss')
      $lblSaved.ForeColor = $C_Success
    }
  }
})

$btnTest.Add_Click({
  try {
    $token = (Get-Content (Join-Path $petdexDir 'runtime\update-token') -Raw -ErrorAction Stop).Trim()
    $text = @($script:phraseVariants['done'] | ForEach-Object { [string]$_ } | Where-Object { $_.Trim() } | Select-Object -First 1)
    if (-not $text -or $text.Count -eq 0) { $text = 'Проверка связи' }
    $body = [ordered]@{
      session_id = 'opencode-pets'; agent = 'opencode'; status = 'completed'; summary = [string]$text
    } | ConvertTo-Json -Compress
    $bytes = [Text.Encoding]::UTF8.GetBytes($body)
    Invoke-WebRequest -Uri 'http://127.0.0.1:7777/bubble' -Method Post -Headers @{ 'X-Petdex-Update-Token' = $token } -ContentType 'application/json; charset=utf-8' -Body $bytes -UseBasicParsing -TimeoutSec 5 | Out-Null
    $lblSaved.Text = 'Облачко отправлено.'
    $lblSaved.ForeColor = $C_Success
  } catch {
    [System.Windows.Forms.MessageBox]::Show("Petdex не отвечает. Запущен ли он?`n$($_.Exception.Message)")
  }
})

$btnFolder.Add_Click({
  New-Item -ItemType Directory -Force -Path $petsDir | Out-Null
  Start-Process explorer.exe $petsDir
})

$btnTheme.Add_Click({
  $next = if ($script:theme -eq 'dark') { 'light' } else { 'dark' }
  Load-Palette $next
  Apply-Theme
})

$btnPetdexMenu.Add_Click({
  Show-PetdexMenu
})

$btnClose.Add_Click({ $form.Close() })

function Bring-SettingsToFront {
  if (-not $form) { return }
  $form.WindowState = 'Normal'
  $form.TopMost = $true
  $form.Activate()
  $form.BringToFront()
  if ($script:bringTimer) {
    $script:bringTimer.Stop()
    $script:bringTimer.Dispose()
  }
  $script:bringTimer = New-Object System.Windows.Forms.Timer
  $script:bringTimer.Interval = 1200
  $script:bringTimer.Add_Tick({
    $form.TopMost = $false
    $script:bringTimer.Stop()
    $script:bringTimer.Dispose()
    $script:bringTimer = $null
  })
  $script:bringTimer.Start()
}

$form.Add_Shown({
  $form.WindowState = 'Normal'
  if (-not ('Win32.Dwm' -as [type])) {
    Add-Type -Name Dwm -Namespace Win32 -MemberDefinition @'
[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);
'@
  }
  Layout-Form
  Apply-Theme
  $script:previewStartTimer = New-Object System.Windows.Forms.Timer
  $script:previewStartTimer.Interval = 150
  $script:previewStartTimer.Add_Tick({
    $script:previewStartTimer.Stop()
    $script:previewStartTimer.Dispose()
    $script:previewStartTimer = $null
    Update-PetPreview
  })
  $script:previewStartTimer.Start()
  Bring-SettingsToFront
  if ($script:activateEvent) {
    $script:activateTimer = New-Object System.Windows.Forms.Timer
    $script:activateTimer.Interval = 500
    $script:activateTimer.Add_Tick({
      if ($script:activateEvent -and $script:activateEvent.WaitOne(0)) {
        Bring-SettingsToFront
      }
    })
    $script:activateTimer.Start()
  }
})

$form.Add_FormClosed({
  Clear-PetPreview
  if ($picPet.Image) { $picPet.Image.Dispose() }
  if ($picCustom.Image) { $picCustom.Image.Dispose() }
  if ($script:previewStartTimer) {
    $script:previewStartTimer.Stop()
    $script:previewStartTimer.Dispose()
    $script:previewStartTimer = $null
  }
  if ($script:bringTimer) {
    $script:bringTimer.Stop()
    $script:bringTimer.Dispose()
    $script:bringTimer = $null
  }
  if ($script:activateTimer) {
    $script:activateTimer.Stop()
    $script:activateTimer.Dispose()
    $script:activateTimer = $null
  }
  if ($script:activateEvent) {
    $script:activateEvent.Dispose()
    $script:activateEvent = $null
  }
  if ($script:instanceMutex) {
    try { $script:instanceMutex.ReleaseMutex() } catch {}
    $script:instanceMutex.Dispose()
    $script:instanceMutex = $null
  }
})

function Layout-Form {
  if (-not $form -or -not $cardPhrases -or -not $bottomBar) { return }
  $clientW = $form.ClientSize.Width
  $clientH = $form.ClientSize.Height
  if ($clientW -lt 500 -or $clientH -lt 500) { return }

  $rightX = 372
  $rightW = $clientW - $rightX - 16
  if ($rightW -lt 500) { $rightW = 500 }
  $barW = $clientW - 32
  if ($barW -lt 700) { $barW = 700 }
  $bottomY = $clientH - 56
  $rightH = $bottomY - 32
  if ($rightH -lt 560) { $rightH = 560 }

  $cardPhrases.Location = New-Object System.Drawing.Point $rightX, 16
  $cardPhrases.Size = New-Object System.Drawing.Size $rightW, $rightH
  $cardPhrases.Region = New-RoundRegion $rightW $rightH 14

  $bottomBar.Location = New-Object System.Drawing.Point 16, $bottomY
  $bottomBar.Size = New-Object System.Drawing.Size $barW, 40
  $bottomBar.Region = New-RoundRegion $barW 40 12

  $saveX = $barW - 120
  $closeX = $saveX - 98
  $btnSave.Location = New-Object System.Drawing.Point $saveX, 4
  $btnClose.Location = New-Object System.Drawing.Point $closeX, 4
  $lblSaved.Width = [Math]::Max(100, $closeX - 614 - 8)

  $phrasesScroll.Width = [Math]::Max(320, $rightW - 32)
  $phrasesScroll.Height = [Math]::Max(200, $rightH - 124)

  $countToggleX = $rightW - 54
  $countLabelX = $countToggleX - 128
  $enabledToggleX = $countLabelX - 48
  $enabledLabelX = $enabledToggleX - 72
  $lblCount.Location = New-Object System.Drawing.Point $countLabelX, 16
  $tglCount.Location = New-Object System.Drawing.Point $countToggleX, 16
  $lblEnabled.Location = New-Object System.Drawing.Point $enabledLabelX, 16
  $tglEnabled.Location = New-Object System.Drawing.Point $enabledToggleX, 16
  $cardPhrases.Controls[0].Width = 220
}

function Show-PetdexMenu {
  $dlg = New-Object System.Windows.Forms.Form
  $dlg.Text = 'Меню Petdex — по-русски'
  $dlg.Size = New-Object System.Drawing.Size 640, 660
  $dlg.StartPosition = 'CenterParent'
  $dlg.FormBorderStyle = 'FixedDialog'
  $dlg.MaximizeBox = $false
  $dlg.MinimizeBox = $false
  $dlg.ShowInTaskbar = $false
  $dlg.BackColor = $C_Bg
  $dlg.ForeColor = $C_Text
  $dlg.Font = New-Object System.Drawing.Font 'Segoe UI', 9
  $dlg.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None
  if ($form.Icon) { $dlg.Icon = $form.Icon }

  $dlg.Controls.Add((New-Label 'Меню по ПКМ на питомце — это меню самого Petdex, оно на английском. Ниже — перевод и те же действия по-русски.' 16 16 608 40 'muted'))

  $ws = Read-JsonFile $settingsPath
  $always = if ($ws) { $ws.always_on_top -ne $false } else { $true }
  $bubbles = if ($ws) { $ws.bubbles_enabled -ne $false } else { $true }
  $focus = if ($ws) { $ws.focus_mode -eq $true } else { $false }
  $login = if ($ws) { $ws.launch_at_login -eq $true } else { $false }

  $lblAlways = New-Label 'Поверх всех окон' 16 72 300 20 'text'
  $lblAlways.Cursor = [System.Windows.Forms.Cursors]::Hand
  $dlg.Controls.Add($lblAlways)
  $tglAlways = New-Toggle $always 540 70
  $dlg.Controls.Add($tglAlways)
  $lblAlways.Add_Click({ $tglAlways.Tag.checked = -not $tglAlways.Tag.checked; $tglAlways.Invalidate() }.GetNewClosure())

  $lblBubbles = New-Label 'Показывать облачка' 16 110 300 20 'text'
  $lblBubbles.Cursor = [System.Windows.Forms.Cursors]::Hand
  $dlg.Controls.Add($lblBubbles)
  $tglBubbles = New-Toggle $bubbles 540 108
  $dlg.Controls.Add($tglBubbles)
  $lblBubbles.Add_Click({ $tglBubbles.Tag.checked = -not $tglBubbles.Tag.checked; $tglBubbles.Invalidate() }.GetNewClosure())

  $lblFocus = New-Label 'Режим фокуса' 16 148 300 20 'text'
  $lblFocus.Cursor = [System.Windows.Forms.Cursors]::Hand
  $dlg.Controls.Add($lblFocus)
  $tglFocus = New-Toggle $focus 540 146
  $dlg.Controls.Add($tglFocus)
  $lblFocus.Add_Click({ $tglFocus.Tag.checked = -not $tglFocus.Tag.checked; $tglFocus.Invalidate() }.GetNewClosure())

  $lblLogin = New-Label 'Запускать при входе' 16 186 300 20 'text'
  $lblLogin.Cursor = [System.Windows.Forms.Cursors]::Hand
  $dlg.Controls.Add($lblLogin)
  $tglLogin = New-Toggle $login 540 184
  $dlg.Controls.Add($tglLogin)
  $lblLogin.Add_Click({ $tglLogin.Tag.checked = -not $tglLogin.Tag.checked; $tglLogin.Invalidate() }.GetNewClosure())

  $btnShuffle = New-Button 'Перемешать питомца' 16 230 180 34
  $dlg.Controls.Add($btnShuffle)
  $btnShuffle.Add_Click({
    $currentSettings = Read-JsonFile $settingsPath
    $current = if ($currentSettings) { $currentSettings.active_pet } else { $null }
    $candidates = @($script:petIds | Where-Object { $_ -ne $current })
    if ($candidates.Count -gt 0) {
      $pick = Get-Random -InputObject $candidates
      Set-ActivePet $pick
      [void](Restart-Petdex)
      $dlg.Close()
    }
  }.GetNewClosure())

  $btnReset = New-Button 'Сбросить позицию' 204 230 170 34
  $dlg.Controls.Add($btnReset)
  $btnReset.Add_Click({
    [void](Restart-Petdex)
    $dlg.Close()
  }.GetNewClosure())

  $btnQuit = New-Button 'Выйти из Petdex' 382 230 160 34
  $dlg.Controls.Add($btnQuit)
  $btnQuit.Add_Click({
    Get-Process petdex-windows -ErrorAction SilentlyContinue | Stop-Process -Force
    $dlg.Close()
  }.GetNewClosure())

  $btnClose = New-Button 'Закрыть' 550 230 74 34
  $dlg.Controls.Add($btnClose)
  $btnClose.Add_Click({ $dlg.Close() }.GetNewClosure())

  $translation = New-TextInput $true
  $translation.Location = New-Object System.Drawing.Point 16, 290
  $translation.Size = New-Object System.Drawing.Size 608, 250
  $translation.ReadOnly = $true
  $translation.Font = New-Object System.Drawing.Font 'Consolas', 9
  $translation.Lines = @(
    'Settings... — Настройки…',
    'Installed Pets — Установленные питомцы',
    'Use Selected — Использовать выбранного',
    'Open Pets Folder — Открыть папку питомцев',
    'Browse petdex.dev — Открыть каталог Petdex',
    'Coding Agents — Подключение агентов',
    'Appearance & Test — Внешний вид и тест',
    'Always on Top — Поверх всех окон',
    'Show Bubbles — Показывать облачка',
    'Focus Mode — Режим фокуса',
    'Launch at Login — Запускать при входе',
    'Size — Размер',
    'Shuffle Pet — Сменить питомца',
    'Send Test Bubble — Тестовое облачко',
    'Cycle State — Сменить состояние',
    'Reset Position — Сбросить позицию',
    'Quit Petdex — Выйти из Petdex'
  )
  $dlg.Controls.Add($translation)

  $btnSave = New-Button 'Сохранить и перезапустить' 16 560 250 34 $true
  $dlg.Controls.Add($btnSave)
  $btnSave.Add_Click({
    $ws = Read-JsonFile $settingsPath
    $obj = [ordered]@{}
    if ($ws) { foreach ($p in $ws.PSObject.Properties) { $obj[$p.Name] = $p.Value } }
    if (-not $obj.Contains('active_pet')) { $obj['active_pet'] = 'dario' }
    if (-not $obj.Contains('scale_percent')) { $obj['scale_percent'] = 100 }
    $obj['always_on_top'] = [bool]$tglAlways.Tag.checked
    $obj['bubbles_enabled'] = [bool]$tglBubbles.Tag.checked
    $obj['focus_mode'] = [bool]$tglFocus.Tag.checked
    $obj['launch_at_login'] = [bool]$tglLogin.Tag.checked
    [IO.File]::WriteAllText($settingsPath, ($obj | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
    [void](Restart-Petdex)
    $dlg.Close()
  }.GetNewClosure())

  $btnClose2 = New-Button 'Закрыть' 540 560 84 34
  $dlg.Controls.Add($btnClose2)
  $btnClose2.Add_Click({ $dlg.Close() }.GetNewClosure())

  $dlg.Add_Shown({
    $dark = if ($script:theme -eq 'dark') { 1 } else { 0 }
    try {
      $result = [Win32.Dwm]::DwmSetWindowAttribute($dlg.Handle, 20, [ref]$dark, 4)
      if ($result -ne 0) { [void][Win32.Dwm]::DwmSetWindowAttribute($dlg.Handle, 19, [ref]$dark, 4) }
    } catch {}
  }.GetNewClosure())

  [void]$dlg.ShowDialog($form)
  $dlg.Dispose()

  $wsAfter = Read-JsonFile $settingsPath
  if ($wsAfter -and $wsAfter.active_pet) {
    $idxAfter = [array]::IndexOf($script:petIds, $wsAfter.active_pet)
    if ($idxAfter -ge 0) {
      $script:initialActive = $wsAfter.active_pet
      Select-PetIndex $idxAfter
    }
  }
}

$form.Add_Resize({ Layout-Form })
$script:uiReady = $true
Layout-Form
[void]$form.ShowDialog()
