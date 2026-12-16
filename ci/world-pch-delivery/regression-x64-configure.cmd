@echo off
call "%WORLD_PCH_REGRESSION_VCVARS%" arm64_x64 -vcvars_ver=14.44.35207
if errorlevel 1 exit /b %errorlevel%
%WORLD_PCH_REGRESSION_CMAKE_COMMAND%
exit /b %errorlevel%
