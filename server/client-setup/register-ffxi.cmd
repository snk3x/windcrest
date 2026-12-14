@echo off
rem Registers the copied FFXI install at G:\FFXI. Right-click > Run as administrator.
rem 1) Backs up the current PlayOnlineUS registry key  2) imports ffxi-install-folder.reg
rem 3) COM-registers PlayOnline and FFXI DLLs with 32-bit regsvr32 (what the installer does).

net session >nul 2>&1 || (echo Run this as administrator. & pause & exit /b 1)
cd /d "%~dp0"

set BK=%~dp0registry-backup-%RANDOM%.reg
reg export "HKLM\SOFTWARE\WOW6432Node\PlayOnlineUS" "%BK%" /y >nul && echo Backup: %BK%

reg import "%~dp0ffxi-install-folder.reg" || (echo reg import failed & pause & exit /b 1)

set R=%SystemRoot%\SysWOW64\regsvr32.exe /s
for %%D in (
  "G:\FFXI\PlayOnlineViewer\viewer\com\polcore.dll"
  "G:\FFXI\PlayOnlineViewer\viewer\com\app.dll"
  "G:\FFXI\FINAL FANTASY XI\FFXi.dll"
  "G:\FFXI\FINAL FANTASY XI\FFXiMain.dll"
) do (
  %R% %%D && echo Registered %%~nxD || echo FAILED %%~nxD
)

echo.
echo Check:
reg query "HKLM\SOFTWARE\WOW6432Node\PlayOnlineUS\InstallFolder"
reg query "HKLM\SOFTWARE\Classes\WOW6432Node\CLSID\{3501F5DD-7894-42DF-866A-A2B6527D8049}\InprocServer32" /ve
reg query "HKLM\SOFTWARE\Classes\WOW6432Node\CLSID\{989D790D-6236-11D4-80E9-00105A81E890}\InprocServer32" /ve
pause
