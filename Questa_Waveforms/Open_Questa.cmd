@echo off
setlocal
pushd "%~dp0"
where vsim.exe >nul 2>&1
if errorlevel 1 set "PATH=C:\intelFPGA_lite\22.1std\questa_fse\win64;%PATH%"
vsim.exe -gui -do "do open.do"
if errorlevel 1 pause
popd
