param(
  [switch]$NoStart
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$homeDir = $env:USERPROFILE
$petdexDir = Join-Path $homeDir '.petdex'
$petsDir = Join-Path $petdexDir 'pets'
$configDir = Join-Path $petdexDir 'opencode-pets'
$pluginDir = Join-Path $homeDir '.config\opencode\plugins'
$settingsPath = Join-Path $petdexDir 'windows-settings.json'

Write-Host '=== OpenCode Pets ===' -ForegroundColor Cyan
Write-Host "Модуль: $root"
Write-Host "Питомцы: $petsDir"
Write-Host "Плагин: $(Join-Path $pluginDir 'opencode-pets.js')"
Write-Host ''

New-Item -ItemType Directory -Force -Path $petsDir, $configDir, $pluginDir | Out-Null

$count = 0
Get-ChildItem (Join-Path $root 'pets') -Directory | ForEach-Object {
  $dest = Join-Path $petsDir $_.Name
  New-Item -ItemType Directory -Force -Path $dest | Out-Null
  Copy-Item (Join-Path $_.FullName 'pet.json') (Join-Path $dest 'pet.json') -Force
  Copy-Item (Join-Path $_.FullName 'spritesheet.webp') (Join-Path $dest 'spritesheet.webp') -Force
  $count++
}
Write-Host "Питомцев установлено: $count"

Copy-Item (Join-Path $root 'plugin\opencode-pets.js') (Join-Path $pluginDir 'opencode-pets.js') -Force
Write-Host 'Плагин OpenCode установлен.'

$configPath = Join-Path $configDir 'config.json'
if (-not (Test-Path $configPath)) {
  Copy-Item (Join-Path $root 'config.example.json') $configPath -Force
  Write-Host 'Конфиг реплик создан.'
} else {
  Write-Host 'Конфиг реплик уже есть, не трогаю.'
}

if (-not (Test-Path $settingsPath)) {
  $settings = [ordered]@{
    active_pet = 'dario'
    always_on_top = $true
    bubbles_enabled = $true
    focus_mode = $false
    launch_at_login = $false
    scale_percent = 100
  }
  [IO.File]::WriteAllText($settingsPath, ($settings | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
  Write-Host 'Настройки Petdex созданы, активный питомец: dario.'
} else {
  Write-Host 'Настройки Petdex уже есть, не трогаю.'
}

$exe = Join-Path $env:LOCALAPPDATA 'Petdex\petdex-windows.exe'
if (Test-Path $exe) {
  if (-not $NoStart -and -not (Get-Process petdex-windows -ErrorAction SilentlyContinue)) {
    Start-Process $exe
    Write-Host 'Petdex запущен.'
  } else {
    Write-Host 'Petdex уже запущен или запуск отключён.'
  }
} else {
  Write-Host 'Petdex не найден. Скачайте: https://petdex.dev/en/download' -ForegroundColor Yellow
}

function Set-ShortcutAppId($shortcutPath) {
  if (-not (Test-Path $shortcutPath)) { return }
  if (-not ('ShortcutAppId' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

[ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IPropertyStore {
    uint GetCount();
    void GetAt(uint iProp, out PROPERTYKEY pkey);
    void GetValue(ref PROPERTYKEY key, out PROPVARIANT pv);
    void SetValue(ref PROPERTYKEY key, ref PROPVARIANT pv);
    void Commit();
}
[StructLayout(LayoutKind.Sequential, Pack = 4)]
struct PROPERTYKEY { public Guid fmtid; public uint pid; }
[StructLayout(LayoutKind.Explicit)]
struct PROPVARIANT { [FieldOffset(0)] public ushort vt; [FieldOffset(8)] public IntPtr pwszVal; }
public static class ShortcutAppId {
    [DllImport("shell32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern int SHGetPropertyStoreFromParsingName(string pszPath, IntPtr pbc, uint flags, ref Guid riid, out IPropertyStore ppv);
    [DllImport("ole32.dll")]
    static extern int PropVariantClear(ref PROPVARIANT pvar);
    public static void Set(string path, string appId) {
        Guid iid = new Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99");
        IPropertyStore store;
        int hr = SHGetPropertyStoreFromParsingName(path, IntPtr.Zero, 2, ref iid, out store);
        if (hr != 0) Marshal.ThrowExceptionForHR(hr);
        var key = new PROPERTYKEY();
        key.fmtid = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3");
        key.pid = 5;
        var pv = new PROPVARIANT();
        pv.vt = 31;
        pv.pwszVal = Marshal.StringToCoTaskMemUni(appId);
        try {
            store.SetValue(ref key, ref pv);
            store.Commit();
        } finally {
            PropVariantClear(ref pv);
            Marshal.ReleaseComObject(store);
        }
    }
}
'@ -Language CSharp
  }
  [ShortcutAppId]::Set($shortcutPath, 'OpenCode.Pets.Settings')
}

function New-PetShortcut($path) {
  $shell = New-Object -ComObject WScript.Shell
  $shortcut = $shell.CreateShortcut($path)
  $shortcut.TargetPath = Join-Path $root 'settings.cmd'
  $shortcut.WorkingDirectory = $root
  $icon = Join-Path $env:LOCALAPPDATA 'Petdex\petdex.ico'
  if (Test-Path $icon) { $shortcut.IconLocation = $icon }
  $shortcut.Description = 'OpenCode Pets — настройки'
  $shortcut.WindowStyle = 1
  $shortcut.Save()
  Set-ShortcutAppId $path
}

try {
  $desktop = [Environment]::GetFolderPath('Desktop')
  if ($desktop) {
    $lnk = Join-Path $desktop 'OpenCode Pets.lnk'
    New-PetShortcut $lnk
    Write-Host "Ярлык на рабочем столе: $lnk"
  }
  $startMenu = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'
  if (Test-Path $startMenu) {
    $lnk = Join-Path $startMenu 'OpenCode Pets.lnk'
    New-PetShortcut $lnk
    Write-Host "Ярлык в меню Пуск: $lnk"
  }
} catch {
  Write-Host 'Ярлык создать не удалось, запускайте settings.cmd вручную.' -ForegroundColor Yellow
}

Write-Host ''
Write-Host 'Готово. Перезапустите OpenCode Desktop, чтобы он подхватил плагин.' -ForegroundColor Green
Write-Host 'Реплики и PNG: ярлык OpenCode Pets на рабочем столе или settings.cmd'
