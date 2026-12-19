@echo off
setlocal enabledelayedexpansion
cd /d "%~dp0"
set CSC=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe
if not exist "%CSC%" set CSC=%WINDIR%\Microsoft.NET\Framework\v4.0.30319\csc.exe
if not exist "%CSC%" (
  echo .NET compiler not found.
  pause
  exit /b 1
)
> rsp.txt echo /target:winexe
>> rsp.txt echo /out:COTW_Overlay.exe
>> rsp.txt echo /win32icon:cotw.ico
>> rsp.txt echo /resource:"suivi.ps1",suivi.ps1
>> rsp.txt echo /resource:"potentiel.ps1",potentiel.ps1
>> rsp.txt echo /resource:"suivi.json",suivi.json
>> rsp.txt echo /resource:"cotw.ico",cotw.ico
>> rsp.txt echo /resource:"especes.json",especes.json
>> rsp.txt echo /resource:"especes_en.json",especes_en.json
>> rsp.txt echo /resource:"great_one.json",great_one.json
for %%f in (icones\*.png) do >> rsp.txt echo /resource:"%%f",icones/%%~nxf
>> rsp.txt echo Lanceur.cs
"%CSC%" /nologo @rsp.txt
del rsp.txt
if exist COTW_Overlay.exe (
  echo.
  echo COTW_Overlay.exe created.
) else (
  echo Build failed.
)
pause
