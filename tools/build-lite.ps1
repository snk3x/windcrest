# Builds Windcrest-Lite.zip: launcher + Ashita (with add-ons and Windcrest config) + xiloader, no game files.
# Usage: powershell -ExecutionPolicy Bypass -File tools\build-lite.ps1 -Ashita G:\FFXI\Ashita -Xiloader G:\FFXI\xiloader -Out dist
param(
  [Parameter(Mandatory)] [string]$Ashita,     # a working Ashita v4 folder with XIUI, tCrossBar, tHotBar installed
  [Parameter(Mandatory)] [string]$Xiloader,   # folder containing xiloader.exe (v3+)
  [string]$Out = "dist"
)
$ErrorActionPreference = 'Stop'
$repo  = Split-Path $PSScriptRoot -Parent
$stage = Join-Path $env:TEMP "windcrest-stage\Windcrest"
Remove-Item (Split-Path $stage) -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory $stage | Out-Null

# 1. launcher
$csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
& $csc -nologo -target:winexe "-win32manifest:$repo\launcher\app.manifest" "-win32icon:$repo\launcher\windcrest.ico" `
       -r:System.Security.dll "-out:$stage\WindcrestLauncher.exe" "$repo\launcher\WindcrestLauncher.cs"
if ($LASTEXITCODE) { throw "launcher build failed" }
Copy-Item "$repo\launcher\launcher.ini" $stage
New-Item -ItemType Directory "$stage\launcher" | Out-Null
Copy-Item "$repo\launcher\windcrest.ico" "$stage\launcher\"
Copy-Item "$repo\README.txt" $stage

# 2. Ashita, minus personal/runtime files
robocopy $Ashita "$stage\Ashita" /E /NFL /NDL /NJH /NJS `
  /XD logs screenshots remotecmd backups /XF *.bak* lsb.ini windcrest.ini lsb.txt | Out-Null
Get-ChildItem "$stage\Ashita\config\addons" -Directory -Recurse | Where-Object { $_.Name -match '_\d+$' } | Remove-Item -Recurse -Force
Copy-Item "$repo\ashita\addons\xivchat" "$stage\Ashita\addons\" -Recurse -Force
Copy-Item "$repo\ashita\config\boot\windcrest.template.ini" "$stage\Ashita\config\boot\" -Force
Copy-Item "$repo\ashita\scripts\windcrest.txt" "$stage\Ashita\scripts\" -Force

# 3. xiloader
New-Item -ItemType Directory "$stage\xiloader" | Out-Null
Copy-Item "$Xiloader\xiloader.exe" "$stage\xiloader\"

# 4. zip (Windows bsdtar makes real zips)
New-Item -ItemType Directory $Out -Force | Out-Null
$zip = Join-Path (Resolve-Path $Out) "Windcrest-Lite.zip"
Remove-Item $zip -ErrorAction SilentlyContinue
Push-Location (Split-Path $stage); & "$env:WINDIR\System32\tar.exe" -a -cf $zip Windcrest; Pop-Location
"Built $zip"
