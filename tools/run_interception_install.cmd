@echo off
"E:\dev\wh3mod\tools\Interception\Interception\command line installer\install-interception.exe" /install > "E:\dev\wh3mod\tools\interception_install.log" 2>&1
echo exit=%errorlevel% >> "E:\dev\wh3mod\tools\interception_install.log"
