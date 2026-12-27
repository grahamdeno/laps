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
place; car 202 270; sleep 3; shot 12a; sleep 4
osascript -e 'tell application "Simulator" to activate'; place; car 202 270; sleep 4; shot 12b
place; car 202 290; sleep 9; shot 12c
tail -20 /tmp/con.log | cut -c1-500
xcrun simctl spawn $UDID log show --last 40s --style compact --predicate 'process == "CarPlay" OR process == "CarPlayTemplateUIHost"' 2>/dev/null | grep -i "recap\|jonas\|launch\|activ" | tail -15 | cut -c1-300
