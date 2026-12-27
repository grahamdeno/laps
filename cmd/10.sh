export LANG=en_US.UTF-8
osascript -e 'tell application "System Events" to tell process "Simulator"
set position of (first window whose name contains "iOS") to {0, 31}
set position of (first window whose name contains "CarPlay") to {400, 60}
get {name, position, size} of every window
end tell'
cliclick c:640,80; sleep 1
cliclick c:515,266; for i in 1 2 3; do sleep 4; xcrun simctl io $UDID screenshot --display=external $O/10$i.png 2>/dev/null; done
tail -n +14 /tmp/lldb.log | head -60 | cut -c1-240
