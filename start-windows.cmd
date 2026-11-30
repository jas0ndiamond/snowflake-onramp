@echo off
rem Double-click to start Snowflake (Windows).
setlocal
cd /d "%~dp0"
rem Opened from inside the downloaded zip, Explorer copies only this file to
rem a temporary folder, so the rest of Snowflake isn't next to it.
if not exist "%~dp0bin\snowflake.ps1" goto notextracted
if not exist "%~dp0lib\common.ps1" goto notextracted
if not exist "%~dp0platform\windows.ps1" goto notextracted
rem Started from a PowerShell 7 window, cmd passes on PowerShell 7's module
rem path, and Windows PowerShell 5.1 then can't find some of its own
rem commands. An empty PSModulePath makes it use its default.
set "PSModulePath="
rem No options (a double-click): the separate Firefox, which switches
rem Snowflake on by itself and back on after the page's daily reload.
rem Options given are passed on as they are. (goto rather than a ( ) block,
rem which an argument containing ")" would break.)
if not "%~1"=="" goto withargs
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\snowflake.ps1" --firefox
goto ran
:withargs
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\snowflake.ps1" %*
:ran
set status=%ERRORLEVEL%
echo.
pause
exit /b %status%

:notextracted
echo Snowflake: the rest of the Snowflake folder isn't next to this file.
echo.
echo If you opened it from inside the downloaded zip file:
echo   1. Close this window.
echo   2. Right-click the zip file and choose "Extract All...", then "Extract".
echo   3. In the folder that opens, double-click "start-windows.cmd".
echo.
echo Nothing was changed on your computer.
echo.
pause
exit /b 1
