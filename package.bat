@echo off
setlocal enabledelayedexpansion

:: package.bat - Export Trouble Station for Web
:: Usage: package.bat [release] [godot_path]
:: Examples:
::   package.bat                          - Debug build, auto-find Godot
::   package.bat release                  - Release build
::   package.bat release "C:\Godot\godot.exe"

set "EXPORT_MODE=debug"
set "GODOT_PATH="

:: Parse arguments
if /i "%~1"=="release" (
    set "EXPORT_MODE=release"
    set "GODOT_PATH=%~2"
) else if not "%~1"=="" (
    set "GODOT_PATH=%~1"
)

echo === Trouble Station Web Build ===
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
echo   2. Run with: package.bat [release] "C:\path\to\godot.exe"
exit /b 1

:found_godot
echo Using Godot: %GODOT%
echo Export mode: %EXPORT_MODE%
echo.

:: Create output directory
set "OUTPUT_DIR=%~dp0build.html"
if not exist "%OUTPUT_DIR%" (
    echo Creating output directory: %OUTPUT_DIR%
    mkdir "%OUTPUT_DIR%"
)

:: Run export
echo Exporting Web build...
echo.

"%GODOT%" --headless --path "%~dp0." --export-%EXPORT_MODE% "Web"

if %errorlevel%==0 (
    echo.
    echo === Build Successful! ===
    echo Output: %OUTPUT_DIR%\index.html
    echo.
    echo To test locally, you need a web server. Options:
    echo   Python:  cd build.html ^&^& python -m http.server 8000
    echo   Node:    npx serve build.html
    echo   Then open: http://localhost:8000
) else (
    echo.
    echo === Build Failed ^(exit code: %errorlevel%^) ===
    echo Make sure you have the Web export templates installed in Godot.
    echo Go to: Editor -^> Manage Export Templates -^> Download
    exit /b %errorlevel%
)

endlocal
