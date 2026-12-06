cwebp.exe and dwebp.exe - WebP encoder/decoder from libwebp 1.4.0 (Windows x64).

Source: https://storage.googleapis.com/downloads.webmproject.org/releases/webp/libwebp-1.4.0-windows-x64.zip
Project: https://chromium.googlesource.com/webm/libwebp
License: BSD 3-Clause (Copyright 2010 Google Inc.)

Used by settings.ps1:
- cwebp.exe converts a user PNG into a real WebP atlas that Petdex accepts.
- dwebp.exe decodes an installed pet's spritesheet for the live preview.

If cwebp.exe is missing, settings.ps1 falls back to ffmpeg from PATH.

webview2/ - Microsoft WebView2 SDK (Core, WinForms, Loader), official NuGet package.
Source: https://www.nuget.org/packages/Microsoft.Web.WebView2
License: Microsoft software license terms for the WebView2 SDK (redistributable with apps).
Used by settings.ps1 to render the settings window. The WebView2 Runtime itself ships with Windows 10/11 (Edge).
