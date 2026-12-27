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
car() { local X=$((400+$1*5675/10000)) Y=$((106+$2*5675/10000)); cliclick m:$X,$Y w:200 dd:$X,$Y w:150 du:$X,$Y; }
fresh() { menu Disabled; sleep 3; menu CarPlay; sleep 8; place; }
screencapture -x $O/15.png; sips -Z 1300 $O/15.png > /dev/null
osascript -e 'tell application "System Events" to get {name, frontmost} of every process whose background only is false'
