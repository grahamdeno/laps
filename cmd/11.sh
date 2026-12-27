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
car() { cliclick c:$((400+$1*5675/10000)),$((106+$2*5675/10000)); }
fresh() { menu Disabled; sleep 3; menu CarPlay; sleep 8; place; }
pkill lldb; xcrun simctl terminate $UDID com.grahamdeno.recaplaps; fresh
car 696 100; sleep 4; shot 11set
fresh
(xcrun simctl launch --console-pty $UDID com.grahamdeno.recaplaps -demo -demoScreen home > /tmp/con.log 2>&1 &) ; sleep 8
car 202 282; sleep 3; shot 11a; sleep 5; shot 11b; sleep 6; shot 11c; phone 11p
tail -20 /tmp/con.log | cut -c1-400; xcrun simctl spawn $UDID launchctl list | grep -i recap
