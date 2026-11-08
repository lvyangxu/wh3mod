@echo off
cd /d E:\dev\wh3mod\tools
python "E:\dev\wh3mod\tools\interception_click.py" test > "E:\dev\wh3mod\tools\interception_test.log" 2>&1
echo exit=%errorlevel% >> "E:\dev\wh3mod\tools\interception_test.log"
