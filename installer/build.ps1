# Makes the Trezora setup: release build, then installer\output\Trezora-Setup-<version>.exe
# Run in PowerShell from the short path (the long one is too long for the
# C++ build):
#   cd C:\Users\Emafunda\trezora
#   .\installer\build.ps1
#   .\installer\build.ps1 -Server http://127.0.0.1:8000   # only to try a test server;
#   without it the app uses the online server (api.trezorapos.co.tz)
param(
  [string]$Server = ""
)
# Not "Stop": Windows PowerShell treats any notice a tool prints as an
# error then. Each step checks its exit code instead.
$ErrorActionPreference = "Continue"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

# Version from pubspec.yaml ("1.2.0+5" -> 1.2.0).
$line = Select-String -Path pubspec.yaml -Pattern '^version:\s*([0-9.]+)' | Select-Object -First 1
$version = $line.Matches[0].Groups[1].Value
Write-Host "Trezora $version"

$defines = @()
if ($Server -ne "") { $defines += "--dart-define=TREZORA_SERVER=$Server" }
flutter build windows --release --no-pub @defines
if ($LASTEXITCODE -ne 0) { throw "flutter build failed" }

# Microsoft's C++ runtime, app-local.
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = & $vswhere -latest -products * -property installationPath
$crt = Get-ChildItem "$vs\VC\Redist\MSVC\*\x64\Microsoft.VC14*.CRT" -Directory |
  Sort-Object FullName | Select-Object -Last 1
if ($null -eq $crt) { throw "Visual Studio's C++ redistributable folder was not found" }
$runtime = Join-Path $PSScriptRoot "runtime"
New-Item -ItemType Directory -Force $runtime | Out-Null
Copy-Item "$($crt.FullName)\msvcp140*.dll", "$($crt.FullName)\vcruntime140*.dll", "$($crt.FullName)\concrt140.dll" $runtime -Force

$iscc = @(
  "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe",
  "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
  "$env:ProgramFiles\Inno Setup 6\ISCC.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($null -eq $iscc) { throw "Inno Setup 6 is not installed (jrsoftware.org/isdl.php)" }
& $iscc "/DAppVersion=$version" (Join-Path $PSScriptRoot "trezora.iss")
if ($LASTEXITCODE -ne 0) { throw "Inno Setup failed" }
Write-Host "Done: installer\output\Trezora-Setup-$version.exe"
