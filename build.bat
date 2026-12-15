@echo off
rem ===========================================================================
rem  MazeForge32 - command-line build with Microsoft MASM (ml.exe) + link.exe
rem
rem  Run from an "x86 Native Tools Command Prompt for VS" (so ml.exe is the
rem  32-bit assembler).  Irvine32 must be installed (default C:\Irvine).
rem
rem      build.bat            build   build\MazeForge32.exe
rem      build.bat run        build and run
rem ===========================================================================
setlocal
if "%IRVINE%"=="" set IRVINE=C:\Irvine

if not exist build mkdir build

for %%M in (main grid generate solve draw fileio) do (
    ml /c /coff /nologo /Zi /Isrc /I"%IRVINE%" /Fo"build\%%M.obj" "src\%%M.asm"
    if errorlevel 1 goto :fail
)

link /nologo /DEBUG /SUBSYSTEM:CONSOLE /ENTRY:main /SAFESEH:NO ^
     /LIBPATH:"%IRVINE%" /OUT:build\MazeForge32.exe ^
     build\main.obj build\grid.obj build\generate.obj build\solve.obj ^
     build\draw.obj build\fileio.obj Irvine32.lib kernel32.lib user32.lib
if errorlevel 1 goto :fail

echo.
echo Build OK: build\MazeForge32.exe
if /I "%1"=="run" build\MazeForge32.exe
goto :eof

:fail
echo.
echo BUILD FAILED
exit /b 1
