@echo off
setlocal
for /f "delims=" %%S in ('rustc --print sysroot') do set "RUST_SYSROOT=%%S"
if not defined RUST_SYSROOT exit /b 1
"%RUST_SYSROOT%\lib\rustlib\x86_64-pc-windows-gnu\bin\rust-lld.exe" -flavor gnu %*
exit /b %errorlevel%
