export LANG=en_US.UTF-8
shot() { xcrun simctl io $UDID screenshot --display=external $O/$1.png >/dev/null 2>&1; }
phone() { xcrun simctl io $UDID screenshot $O/$1.png >/dev/null 2>&1; sips -Z 900 $O/$1.png >/dev/null; }
menu() { osascript -e 'tell application "Simulator" to activate' -e "tell application \"System Events\" to tell process \"Simulator\" to click (first menu item of menu 1 of menu item \"External Displays\" of menu 1 of menu bar item \"I/O\" of menu bar 1 whose name contains \"$1\")" >/dev/null; }
place() { osascript -e 'tell application "System Events" to tell process "Simulator"
set position of (first window whose name contains "iOS") to {0, 31}
set position of (first window whose name contains "CarPlay") to {400, 60}
perform action "AXRaise" of (first window whose name contains "CarPlay")
end tell' >/dev/null; sleep 1; }
# car X Y in the 800x480 picture
car() { local X=$((432+$1*494/1000)) Y=$((120+$2*500/1000)); cliclick m:$X,$Y w:200 dd:$X,$Y w:150 du:$X,$Y; }
fresh() { menu Disabled; sleep 3; menu CarPlay; sleep 8; place; }
xcrun simctl terminate $UDID com.grahamdeno.recaplaps; xcrun simctl install $UDID "$APP"; xcrun simctl privacy $UDID grant microphone com.grahamdeno.recaplaps
xcrun simctl launch $UDID com.grahamdeno.recaplaps -demo -demoScreen home; sleep 5; fresh
car 202 282; sleep 3; car 745 45; sleep 3; shot 20a; car 363 268; sleep 3; shot 20b; sleep 3; car 330 408; sleep 2; shot 20c
car 745 45; sleep 2; car 535 268; sleep 3; shot 20d; car 330 408; sleep 1; car 745 45; sleep 2;  car 190 268; sleep 4; shot 20e; car 570 408; sleep 3; shot 20f
car 745 45; sleep 2; car 700 268; sleep 4; shot 20g; sleep 14; shot 20h
ls ~/Library/Logs/DiagnosticReports
