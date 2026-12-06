$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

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
  Add-Type -Name Dpi -Namespace Win32 -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr value);
'@
  [void][Win32.Dpi]::SetProcessDpiAwarenessContext([IntPtr](-4))
} catch {}

try {
  Add-Type -Name ShellApp -Namespace Win32 -MemberDefinition @'
[DllImport("shell32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
public static extern int SetCurrentProcessExplicitAppUserModelID(string AppID);
'@
  [void][Win32.ShellApp]::SetCurrentProcessExplicitAppUserModelID('OpenCode.Pets.Settings')
} catch {}

Add-Type -Name DpiGet -Namespace Win32 -MemberDefinition @'
[DllImport("user32.dll")] public static extern uint GetDpiForSystem();
'@

Add-Type -Name Dwm -Namespace Win32 -MemberDefinition @'
[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);
'@

$debugLog = Join-Path $env:TEMP 'opencode-pets-webview.log'
function WLog($m) { try { [IO.File]::AppendAllText($debugLog, "$m`n") } catch {} }

$homeDir = $env:USERPROFILE
$petdexDir = Join-Path $homeDir '.petdex'
$petsDir = Join-Path $petdexDir 'pets'
$configDir = Join-Path $petdexDir 'opencode-pets'
$configPath = Join-Path $configDir 'config.json'
$settingsPath = Join-Path $petdexDir 'windows-settings.json'
$customDir = Join-Path $petsDir 'custom'
$uiDir = Join-Path $root 'ui'
$webviewDir = Join-Path $root 'tools\webview2'
$webviewData = Join-Path $configDir 'webview'
$phraseKeys = @('start', 'thinking', 'tool', 'done', 'error')

$DefaultPhrases = [ordered]@{
  start = @('Погнали.')
  thinking = @('Думаю…', 'Ещё немного…')
  tool = @(
    '{action}', '{action} — погнали',
    'Читаю {file}', 'Смотрю {file}',
    'Вызываю {tool}', '{tool} в работе',
    'Запускаю {cmd}', 'Команда: {cmd}',
    'Ищу {pattern}', 'Поиск: {pattern}',
    'Работаю в {project}', 'Проект: {project}'
  )
  done = @('Готово.', 'Сделано.', 'Агентов в работе: {count}', 'Ещё заняты: {count}')
  error = @('Ошибка: {error}', 'Сбой в {tool}: {error}', 'Не вышло: {error}')
}

function Read-JsonFile($path) {
  if (-not (Test-Path $path)) { return $null }
  try { return Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return $null }
}

function Write-JsonFile($path, $obj) {
  $parent = Split-Path -Parent $path
  if ($parent) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
  [IO.File]::WriteAllText($path, ($obj | ConvertTo-Json -Depth 20), [Text.UTF8Encoding]::new($false))
}

function Get-Config {
  $cfg = Read-JsonFile $configPath
  $out = [ordered]@{
    enabled = if ($cfg -and $null -ne $cfg.enabled) { [bool]$cfg.enabled } else { $true }
    showCount = if ($cfg -and $null -ne $cfg.showCount) { [bool]$cfg.showCount } else { $true }
    theme = if ($cfg -and ($cfg.theme -eq 'light' -or $cfg.theme -eq 'dark')) { [string]$cfg.theme } else { 'dark' }
    lang = if ($cfg -and $cfg.lang -eq 'en') { 'en' } else { 'ru' }
    avatar = if ($cfg -and $cfg.avatar) { [string]$cfg.avatar } else { '' }
    phrases = [ordered]@{}
  }
  foreach ($k in $phraseKeys) {
    $value = $null
    if ($cfg -and $cfg.phrases) {
      if ($cfg.phrases -is [System.Collections.IDictionary]) { $value = $cfg.phrases[$k] }
      elseif ($cfg.phrases.PSObject.Properties[$k]) { $value = $cfg.phrases.$k }
    }
    $list = @($value | ForEach-Object { [string]$_ } | Where-Object { $_ -ne $null -and $_.Trim() -ne '' })
    if ($list.Count -eq 0) { $list = @($DefaultPhrases[$k]) }
    $out.phrases[$k] = $list
  }
  return $out
}

function Write-Config($cfg) {
  $out = [ordered]@{
    enabled = if ($cfg -and $null -ne $cfg.enabled) { [bool]$cfg.enabled } else { $true }
    showCount = if ($cfg -and $null -ne $cfg.showCount) { [bool]$cfg.showCount } else { $true }
    theme = if ($cfg -and ($cfg.theme -eq 'light' -or $cfg.theme -eq 'dark')) { [string]$cfg.theme } else { 'dark' }
    lang = if ($cfg -and $cfg.lang -eq 'en') { 'en' } else { 'ru' }
    avatar = if ($cfg -and $cfg.avatar) { [string]$cfg.avatar } else { '' }
    phrases = [ordered]@{}
  }
  foreach ($k in $phraseKeys) {
    $value = $null
    if ($cfg -and $cfg.phrases) {
      if ($cfg.phrases -is [System.Collections.IDictionary]) { $value = $cfg.phrases[$k] }
      elseif ($cfg.phrases.PSObject.Properties[$k]) { $value = $cfg.phrases.$k }
    }
    $list = @($value | ForEach-Object { [string]$_ } | Where-Object { $_ -ne $null -and $_.Trim() -ne '' })
    if ($list.Count -eq 0) { $list = @($DefaultPhrases[$k]) }
    $out.phrases[$k] = $list
  }
  Write-JsonFile $configPath $out
}

function Set-ActivePet($id) {
  if (-not $id) { return }
  New-Item -ItemType Directory -Force -Path $petdexDir | Out-Null
  $ws = Read-JsonFile $settingsPath
  $obj = [ordered]@{}
  if ($ws) { foreach ($p in $ws.PSObject.Properties) { $obj[$p.Name] = $p.Value } }
  if (-not $obj.Contains('always_on_top')) { $obj['always_on_top'] = $true }
  if (-not $obj.Contains('bubbles_enabled')) { $obj['bubbles_enabled'] = $true }
  if (-not $obj.Contains('focus_mode')) { $obj['focus_mode'] = $false }
  if (-not $obj.Contains('launch_at_login')) { $obj['launch_at_login'] = $false }
  if (-not $obj.Contains('scale_percent')) { $obj['scale_percent'] = 100 }
  $obj['active_pet'] = $id
  Write-JsonFile $settingsPath $obj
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

function Get-PetdexSettings {
  $ws = Read-JsonFile $settingsPath
  return [ordered]@{
    always_on_top = if ($ws -and $null -ne $ws.always_on_top) { [bool]$ws.always_on_top } else { $true }
    bubbles_enabled = if ($ws -and $null -ne $ws.bubbles_enabled) { [bool]$ws.bubbles_enabled } else { $true }
    focus_mode = if ($ws -and $ws.focus_mode -eq $true) { $true } else { $false }
    launch_at_login = if ($ws -and $ws.launch_at_login -eq $true) { $true } else { $false }
    scale_percent = if ($ws -and $ws.scale_percent) { [int]$ws.scale_percent } else { 100 }
  }
}

function Get-Pets($active) {
  $list = New-Object System.Collections.Generic.List[object]
  if (Test-Path $petsDir) {
    foreach ($d in Get-ChildItem $petsDir -Directory | Sort-Object Name) {
      if (-not (Test-Path (Join-Path $d.FullName 'spritesheet.webp'))) { continue }
      $name = $d.Name
      $metaPath = Join-Path $d.FullName 'pet.json'
      if (Test-Path $metaPath) {
        try {
          $meta = Get-Content $metaPath -Raw -Encoding UTF8 | ConvertFrom-Json
          if ($meta.displayName) { $name = [string]$meta.displayName }
          elseif ($meta.name) { $name = [string]$meta.name }
        } catch {}
      }
      $list.Add([ordered]@{
        id = $d.Name
        name = $name
        slug = $d.Name
        spritesheet = "https://opencode.pets.pets/$($d.Name)/spritesheet.webp"
        active = ($d.Name -eq $active)
      })
    }
  }
  $ids = @($list | ForEach-Object { $_.id })
  if ($active -and ($ids -notcontains $active) -and $list.Count -gt 0) {
    $active = $list[0].id
    foreach ($p in $list) { $p.active = ($p.id -eq $active) }
  }
  return @{ pets = $list; active = $active }
}

function Build-Atlas($sourcePath, $outPath) {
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
    $src = [System.Drawing.Image]::FromFile($sourcePath)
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
  $bmp.Save($outPath, [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
}

function Convert-ToWebp($pngPath, $outPath) {
  Remove-Item $outPath -Force -ErrorAction SilentlyContinue
  $cwebp = Join-Path $root 'tools\cwebp.exe'
  if (Test-Path $cwebp) {
    & $cwebp -quiet -lossless -q 100 -alpha_q 100 -o $outPath $pngPath
    if ($LASTEXITCODE -ne 0) { throw "cwebp вернул код $LASTEXITCODE" }
    return
  }
  if (Get-Command ffmpeg -ErrorAction SilentlyContinue) {
    & ffmpeg -hide_banner -loglevel error -y -i $pngPath -c:v libwebp -lossless 1 -pix_fmt yuva420p $outPath
    if ($LASTEXITCODE -ne 0) { throw "ffmpeg вернул код $LASTEXITCODE" }
    return
  }
  throw 'Не найден конвертер WebP: положите cwebp.exe в tools\cwebp.exe.'
}

function Send-Web($message) {
  if (-not $script:webView -or -not $script:webView.CoreWebView2) { WLog "send skip $($message.type)"; return }
  try {
    $json = $message | ConvertTo-Json -Depth 20 -Compress
    $script:webView.CoreWebView2.PostWebMessageAsJson($json)
  } catch {
    WLog "send error: $($_.Exception.Message)"
  }
}

function Send-State {
  $cfg = Get-Config
  $ws = Read-JsonFile $settingsPath
  $active = if ($ws -and $ws.active_pet) { [string]$ws.active_pet } else { 'dario' }
  $petInfo = Get-Pets $active
  Send-Web ([ordered]@{
    type = 'state'
    theme = $cfg.theme
    lang = $cfg.lang
    config = $cfg
    activePet = $petInfo.active
    pets = $petInfo.pets
    petdex = Get-PetdexSettings
  })
}

function Send-Toast($ru, $en, $kind = 'ok') {
  Send-Web @{ type = 'toast'; text = $ru; textEn = $en; kind = $kind }
}

function Send-Pets($active) {
  $petInfo = Get-Pets $active
  Send-Web ([ordered]@{
    type = 'pets'
    activePet = $petInfo.active
    pets = $petInfo.pets
  })
}

function Test-Bubble {
  try {
    $tokenPath = Join-Path $petdexDir 'runtime\update-token'
    $token = (Get-Content $tokenPath -Raw -ErrorAction Stop).Trim()
    $cfg = Get-Config
    $all = @($phraseKeys | ForEach-Object { $cfg.phrases[$_] } | Where-Object { $_.Trim() })
    $text = if ($all.Count -gt 0) { Get-Random -InputObject $all } else { 'Проверка связи' }
    $sample = @{
      '{action}' = 'читаю config.json'; '{file}' = 'config.json'; '{tool}' = 'read'
      '{cmd}' = 'npm test'; '{pattern}' = 'TODO'; '{project}' = 'opencode-pets'
      '{count}' = '2'; '{error}' = 'timeout'
    }
    foreach ($k in $sample.Keys) { $text = $text.Replace($k, $sample[$k]) }
    $body = [ordered]@{
      session_id = 'opencode-pets'
      agent = 'opencode'
      status = 'completed'
      summary = [string]$text
    } | ConvertTo-Json -Compress
    $bytes = [Text.Encoding]::UTF8.GetBytes($body)
    Invoke-WebRequest -Uri 'http://127.0.0.1:7777/bubble' -Method Post -Headers @{ 'X-Petdex-Update-Token' = $token } -ContentType 'application/json; charset=utf-8' -Body $bytes -UseBasicParsing -TimeoutSec 5 | Out-Null
    Send-Toast 'Облачко отправлено' 'Bubble sent'
  } catch {
    Send-Toast "Petdex не отвечает: $($_.Exception.Message)" "Petdex is not responding: $($_.Exception.Message)" 'error'
  }
}

function Save-PetdexSettings($settings) {
  $ws = Read-JsonFile $settingsPath
  $obj = [ordered]@{}
  if ($ws) { foreach ($p in $ws.PSObject.Properties) { $obj[$p.Name] = $p.Value } }
  if (-not $obj.Contains('active_pet')) { $obj['active_pet'] = 'dario' }
  if (-not $obj.Contains('scale_percent')) { $obj['scale_percent'] = 100 }
  $obj['always_on_top'] = [bool]$settings.always_on_top
  $obj['bubbles_enabled'] = [bool]$settings.bubbles_enabled
  $obj['focus_mode'] = [bool]$settings.focus_mode
  $obj['launch_at_login'] = [bool]$settings.launch_at_login
  Write-JsonFile $settingsPath $obj
  $ok = Restart-Petdex
  Send-Web @{ type = 'petdex'; petdex = Get-PetdexSettings }
  if ($ok) { Send-Toast 'Petdex перезапущен' 'Petdex restarted' } else { Send-Toast 'Petdex не найден' 'Petdex not found' 'error' }
}

function Set-PetScale($value) {
  $scale = [Math]::Max(50, [Math]::Min(200, [int]$value))
  $ws = Read-JsonFile $settingsPath
  $obj = [ordered]@{}
  if ($ws) { foreach ($p in $ws.PSObject.Properties) { $obj[$p.Name] = $p.Value } }
  if (-not $obj.Contains('active_pet')) { $obj['active_pet'] = 'dario' }
  $obj['scale_percent'] = $scale
  Write-JsonFile $settingsPath $obj
  $ok = Restart-Petdex
  Send-Web @{ type = 'petdex'; petdex = Get-PetdexSettings }
  if ($ok) { Send-Toast "Размер: $scale%" "Size: $scale%" } else { Send-Toast 'Petdex не найден' 'Petdex not found' 'error' }
}

function Rename-Pet($id, $name) {
  $slug = [string]$id
  if ($slug -notmatch '^[a-z0-9][a-z0-9-]*$') { return }
  $dir = Join-Path $petsDir $slug
  if (-not (Test-Path (Join-Path $dir 'spritesheet.webp'))) { return }
  $display = ([string]$name).Trim()
  if (-not $display) { return }
  if ($display.Length -gt 40) { $display = $display.Substring(0, 40) }
  $metaPath = Join-Path $dir 'pet.json'
  $meta = Read-JsonFile $metaPath
  $obj = [ordered]@{}
  if ($meta) { foreach ($p in $meta.PSObject.Properties) { $obj[$p.Name] = $p.Value } }
  if (-not $obj.Contains('id')) { $obj['id'] = $slug }
  if (-not $obj.Contains('spritesheetPath')) { $obj['spritesheetPath'] = 'spritesheet.webp' }
  $obj['displayName'] = $display
  $obj['name'] = $display
  Write-JsonFile $metaPath $obj
  $ws = Read-JsonFile $settingsPath
  $active = if ($ws -and $ws.active_pet) { [string]$ws.active_pet } else { $slug }
  Send-Pets $active
  Send-Toast "Имя: $display" "Name: $display"
}

function Shuffle-Pet {
  $ws = Read-JsonFile $settingsPath
  $current = if ($ws -and $ws.active_pet) { [string]$ws.active_pet } else { '' }
  $petInfo = Get-Pets $current
  $candidates = @($petInfo.pets | Where-Object { $_.id -ne $current })
  if ($candidates.Count -eq 0) {
    Send-Toast 'Нужно хотя бы два питомца' 'At least two pets are required' 'error'
    return
  }
  $pick = Get-Random -InputObject $candidates
  Set-ActivePet $pick.id
  $ok = Restart-Petdex
  Send-Pets $pick.id
  if ($ok) { Send-Toast "Питомец сменён: $($pick.name)" "Pet changed: $($pick.name)" } else { Send-Toast 'Petdex не найден' 'Petdex not found' 'error' }
}

function Apply-Pet($id) {
  if (-not $id) { return }
  Set-ActivePet $id
  $ok = Restart-Petdex
  Send-Pets $id
  if ($ok) { Send-Toast 'Питомец применён' 'Pet applied' } else { Send-Toast 'Petdex не найден' 'Petdex not found' 'error' }
}

function Apply-PngPath($sourcePath, $name) {
  New-Item -ItemType Directory -Force -Path $customDir | Out-Null
  $tempAtlas = Join-Path $env:TEMP ("opencode-pets-" + [guid]::NewGuid().ToString('N') + ".png")
  try {
    Build-Atlas $sourcePath $tempAtlas
    $outAtlas = Join-Path $customDir 'spritesheet.webp'
    Convert-ToWebp $tempAtlas $outAtlas
    $displayName = if ($name -and $name.Trim()) { $name.Trim() } else { 'Мой питомец' }
    $petJson = [ordered]@{
      id = 'custom'
      name = $displayName
      displayName = $displayName
      description = 'Custom PNG avatar'
      spritesheetPath = 'spritesheet.webp'
    }
    Write-JsonFile (Join-Path $customDir 'pet.json') $petJson
    Set-ActivePet 'custom'
    $ok = Restart-Petdex
    Send-Pets 'custom'
    if ($ok) { Send-Toast 'PNG применён, Petdex перезапущен' 'PNG applied, Petdex restarted' } else { Send-Toast 'PNG применён, Petdex не найден' 'PNG applied, Petdex not found' 'error' }
  } finally {
    Remove-Item $tempAtlas -Force -ErrorAction SilentlyContinue
  }
}

function Apply-PngData($dataUrl, $name) {
  $comma = $dataUrl.IndexOf(',')
  if ($comma -lt 0) { throw 'Некорректный PNG' }
  $base64 = $dataUrl.Substring($comma + 1)
  $bytes = [Convert]::FromBase64String($base64)
  $tempSource = Join-Path $env:TEMP ("opencode-pets-source-" + [guid]::NewGuid().ToString('N') + ".png")
  try {
    [IO.File]::WriteAllBytes($tempSource, $bytes)
    Apply-PngPath $tempSource $name
  } finally {
    Remove-Item $tempSource -Force -ErrorAction SilentlyContinue
  }
}

function Choose-Png {
  $dlg = New-Object System.Windows.Forms.OpenFileDialog
  $dlg.Filter = 'PNG|*.png|Картинки|*.png;*.jpg;*.jpeg;*.bmp;*.gif'
  if ($dlg.ShowDialog($script:form) -eq [System.Windows.Forms.DialogResult]::OK) {
    $path = $dlg.FileName
    $bytes = [IO.File]::ReadAllBytes($path)
    $ext = [IO.Path]::GetExtension($path).ToLowerInvariant()
    $mime = switch ($ext) {
      '.jpg' { 'image/jpeg' }
      '.jpeg' { 'image/jpeg' }
      '.bmp' { 'image/bmp' }
      '.gif' { 'image/gif' }
      default { 'image/png' }
    }
    Send-Web @{
      type = 'png'
      path = $path
      dataUrl = "data:$mime;base64," + [Convert]::ToBase64String($bytes)
      name = [IO.Path]::GetFileNameWithoutExtension($path)
    }
  }
}

function Handle-WebMessage($msg) {
  switch ($msg.type) {
    'init' {
      Send-State
    }
    'applyPet' { Apply-Pet $msg.id }
    'save' {
      Write-Config $msg.config
      Set-TitlebarTheme $msg.theme
      Send-Web @{ type = 'saved' }
    }
    'choosePng' { Choose-Png }
    'applyPng' { Apply-PngPath $msg.path $msg.name }
    'applyPngData' { Apply-PngData $msg.dataUrl $msg.name }
    'savePetdex' { Save-PetdexSettings $msg.settings }
    'setScale' { Set-PetScale $msg.value }
    'renamePet' { Rename-Pet $msg.id $msg.name }
    'shuffle' { Shuffle-Pet }
    'restart' {
      $ok = Restart-Petdex
      if ($ok) { Send-Toast 'Petdex перезапущен' 'Petdex restarted' } else { Send-Toast 'Petdex не найден' 'Petdex not found' 'error' }
    }
    'test' { Test-Bubble }
    'openFolder' { Start-Process explorer.exe $petsDir }
    'quitPetdex' {
      Get-Process petdex-windows -ErrorAction SilentlyContinue | Stop-Process -Force
      Send-Toast 'Petdex закрыт' 'Petdex closed'
    }
  }
}

function Wait-Task($task) {
  while (-not $task.IsCompleted) {
    [System.Windows.Forms.Application]::DoEvents()
    Start-Sleep -Milliseconds 10
  }
  return $task.GetAwaiter().GetResult()
}

function Bring-SettingsToFront {
  if (-not $script:form) { return }
  $script:form.WindowState = 'Normal'
  $script:form.TopMost = $true
  $script:form.Activate()
  $script:form.BringToFront()
  if ($script:bringTimer) { $script:bringTimer.Stop(); $script:bringTimer.Dispose() }
  $script:bringTimer = New-Object System.Windows.Forms.Timer
  $script:bringTimer.Interval = 1200
  $script:bringTimer.Add_Tick({
    $script:form.TopMost = $false
    $script:bringTimer.Stop()
    $script:bringTimer.Dispose()
    $script:bringTimer = $null
  })
  $script:bringTimer.Start()
}

# Fail over to the classic window if WebView2 is not available.
$coreDll = Join-Path $webviewDir 'Microsoft.Web.WebView2.Core.dll'
$winFormsDll = Join-Path $webviewDir 'Microsoft.Web.WebView2.WinForms.dll'
$loaderDll = Join-Path $webviewDir 'WebView2Loader.dll'
if (-not (Test-Path $coreDll) -or -not (Test-Path $winFormsDll) -or -not (Test-Path $loaderDll)) {
  $classic = Join-Path $root 'settings-classic.ps1'
  if (Test-Path $classic) {
    Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$classic`""
    exit
  }
  [System.Windows.Forms.MessageBox]::Show('Не найдены файлы WebView2 в tools\webview2.', 'OpenCode Pets')
  exit
}

$env:PATH = "$webviewDir;$env:PATH"
Add-Type -Path $coreDll
Add-Type -Path $winFormsDll

try {
  $browserVersion = [Microsoft.Web.WebView2.Core.CoreWebView2Environment]::GetAvailableBrowserVersionString()
} catch {
  $browserVersion = $null
}
if (-not $browserVersion) {
  $classic = Join-Path $root 'settings-classic.ps1'
  if (Test-Path $classic) {
    Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$classic`""
    exit
  }
  [System.Windows.Forms.MessageBox]::Show('Не установлен WebView2 Runtime. Установите Microsoft Edge WebView2 Runtime.', 'OpenCode Pets')
  exit
}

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
$screenArea = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$scale = [Win32.DpiGet]::GetDpiForSystem() / 96.0
$formWidth = [int][Math]::Min(1120 * $scale, $screenArea.Width * 0.96)
$formHeight = [int][Math]::Min(760 * $scale, $screenArea.Height * 0.96)
$form.Size = New-Object System.Drawing.Size $formWidth, $formHeight
$form.MinimumSize = New-Object System.Drawing.Size -ArgumentList ([int][Math]::Min(880 * $scale, $formWidth)), ([int][Math]::Min(600 * $scale, $formHeight))
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'Sizable'
$form.MaximizeBox = $true
$form.BackColor = [System.Drawing.Color]::FromArgb(15, 16, 18)
$form.ForeColor = [System.Drawing.Color]::FromArgb(245, 245, 247)
$form.Font = New-Object System.Drawing.Font 'Segoe UI', 9
$form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None
$form.ShowInTaskbar = $true
$iconPath = Join-Path $env:LOCALAPPDATA 'Petdex\petdex.ico'
if (Test-Path $iconPath) { try { $form.Icon = New-Object System.Drawing.Icon $iconPath } catch {} }

$webView = New-Object Microsoft.Web.WebView2.WinForms.WebView2
$webView.Dock = [System.Windows.Forms.DockStyle]::Fill
$webView.DefaultBackgroundColor = [System.Drawing.Color]::FromArgb(15, 16, 18)
$form.Controls.Add($webView)
$script:webView = $webView
$script:form = $form

function Set-TitlebarTheme($theme) {
  try {
    $dark = if ($theme -eq 'light') { 0 } else { 1 }
    $result = [Win32.Dwm]::DwmSetWindowAttribute($script:form.Handle, 20, [ref]$dark, 4)
    if ($result -ne 0) { [void][Win32.Dwm]::DwmSetWindowAttribute($script:form.Handle, 19, [ref]$dark, 4) }
  } catch {}
}

$form.Add_Shown({
  $form.WindowState = 'Normal'
  Bring-SettingsToFront
  Set-TitlebarTheme (Get-Config).theme

  try {
    New-Item -ItemType Directory -Force -Path $webviewData | Out-Null
    $environment = Wait-Task ([Microsoft.Web.WebView2.Core.CoreWebView2Environment]::CreateAsync($null, $webviewData, $null))
    [void](Wait-Task ($webView.EnsureCoreWebView2Async($environment)))
    $core = $webView.CoreWebView2
    $core.Settings.AreDefaultContextMenusEnabled = $false
    $core.Settings.AreDevToolsEnabled = $false
    $core.Settings.IsStatusBarEnabled = $false
    $core.Settings.IsZoomControlEnabled = $false
    $core.SetVirtualHostNameToFolderMapping('opencode.pets.ui', $uiDir, [Microsoft.Web.WebView2.Core.CoreWebView2HostResourceAccessKind]::Allow)
    $core.SetVirtualHostNameToFolderMapping('opencode.pets.pets', $petsDir, [Microsoft.Web.WebView2.Core.CoreWebView2HostResourceAccessKind]::Allow)
    $core.add_WebMessageReceived({
      param($sender, $eventArgs)
      try {
        $msg = $eventArgs.WebMessageAsJson | ConvertFrom-Json
        Handle-WebMessage $msg
      } catch {
        WLog "web event error: $($_.Exception.Message)"
        Send-Toast "Ошибка: $($_.Exception.Message)" "Error: $($_.Exception.Message)" 'error'
      }
    })
    $webView.Source = [Uri]'https://opencode.pets.ui/settings.html'
  } catch {
    [System.Windows.Forms.MessageBox]::Show("Не удалось запустить WebView2: $($_.Exception.Message)", 'OpenCode Pets')
    $form.Close()
    return
  }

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

[void]$form.ShowDialog()
