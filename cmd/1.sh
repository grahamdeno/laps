export LANG=en_US.UTF-8
osascript -e 'tell application "Simulator" to activate' -e 'tell application "System Events" to tell process "Simulator" to click (first menu item of menu 1 of menu item "External Displays" of menu 1 of menu bar item "I/O" of menu bar 1 whose name contains "CarPlay")'
sleep 12
osascript -e 'tell application "System Events" to tell process "Simulator" to get {name, position, size} of every window'
xcrun simctl io $UDID screenshot --display=external $O/1a.png
screencapture -x $O/1b.png
which cliclick
