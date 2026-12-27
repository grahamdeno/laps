export LANG=en_US.UTF-8
osascript -e 'tell application "System Events" to tell process "Simulator" to get {name, position, size} of every window'
tail -45 /tmp/lldb.log | cut -c1-240
xcrun simctl spawn $UDID launchctl list | grep -i recap
osascript -e "tell application \"System Events\" to tell process \"Simulator\" to perform action \"AXRaise\" of (first window whose name contains \"CarPlay\")"
osascript -e 'tell application "Simulator" to activate'; sleep 1
cliclick c:507,266; sleep 4; xcrun simctl io $UDID screenshot --display=external $O/9a.png 2>/dev/null
xcrun simctl io $UDID screenshot $O/9p.png 2>/dev/null; sips -Z 900 $O/9p.png >/dev/null
tail -45 /tmp/lldb.log | cut -c1-240
