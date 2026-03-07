@echo off
setlocal enabledelayedexpansion

:: packageApp.bat - Export Trouble Station for Windows (.exe)
:: Usage: packageApp.bat [release] [godot_path]
:: Examples:
::   packageApp.bat                          - Debug build, auto-find Godot
::   packageApp.bat release                  - Release build
::   packageApp.bat release "C:\Godot\godot.exe"
::
:: Requires: Windows Desktop export preset in Godot (Project -^> Export -^> Add -^> Windows Desktop).
:: Install export templates: Editor -^> Manage Export Templates -^> Download

set "EXPORT_MODE=debug"
set "GODOT_PATH="
set "EXPORT_PRESET=Windows Desktop"
set "OUTPUT_EXE=build/Trouble Station.exe"

:: Parse arguments
if /i "%~1"=="release" (
    set "EXPORT_MODE=release"
    set "GODOT_PATH=%~2"
) else if not "%~1"=="" (
    set "GODOT_PATH=%~1"
)

echo === Trouble Station Windows Build ===
echo.

:: Find Godot executable
if defined GODOT_PATH (
    if exist "%GODOT_PATH%" (
        set "GODOT=%GODOT_PATH%"
        goto :found_godot
    )
)

:: Check PATH
where godot >nul 2>&1
if %errorlevel%==0 (
    for /f "delims=" %%i in ('where godot') do set "GODOT=%%i"
    goto :found_godot
)

:: Check common locations
for %%p in (
    "M:\Godot_v4.6.1\Godot_v4.6.1-stable_win64.exe"
    "%LOCALAPPDATA%\Godot\godot.exe"
    "%ProgramFiles%\Godot\godot.exe"
    "C:\Godot\godot.exe"
    "C:\Godot\Godot_v4.5-stable_win64.exe"
) do (
    if exist %%p (
        set "GODOT=%%~p"
        goto :found_godot
    )
)

:: Not found
echo ERROR: Could not find Godot executable.
echo Please either:
echo   1. Add Godot to your PATH
echo   2. Run with: packageApp.bat [release] "C:\path\to\godot.exe"
exit /b 1

:found_godot
echo Using Godot: %GODOT%
echo Export mode: %EXPORT_MODE%
echo.

:: Create output directory for .exe
set "OUTPUT_DIR=%~dp0build"
if not exist "%OUTPUT_DIR%" (
    echo Creating output directory: %OUTPUT_DIR%
    mkdir "%OUTPUT_DIR%"
)

:: Run export
echo Exporting Windows build...
echo.

"%GODOT%" --headless --path "%~dp0." --export-%EXPORT_MODE% "%EXPORT_PRESET%" "%OUTPUT_EXE%"

if %errorlevel%==0 (
    echo.
    echo === Build Successful! ===
    echo Output: %OUTPUT_DIR%\Trouble Station.exe
) else (
    echo.
    echo === Build Failed ^(exit code: %errorlevel%^) ===
    echo Make sure you have:
    echo   1. Windows Desktop export preset: Project -^> Export -^> Add -^> Windows Desktop
    echo   2. Export templates: Editor -^> Manage Export Templates -^> Download
    exit /b %errorlevel%
)

endlocal
