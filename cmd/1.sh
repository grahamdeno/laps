export LANG=en_US.UTF-8
osascript -e 'tell application "System Events" to tell process "Simulator" to perform action "AXRaise" of (first window whose name contains "CarPlay")'
which cliclick; cliclick c:507,266; sleep 2
xcrun simctl io $UDID screenshot --display=external $O/1a.png
sleep 4
xcrun simctl io $UDID screenshot --display=external $O/1b.png
xcrun simctl spawn $UDID launchctl list | grep -i recap
xcrun simctl spawn $UDID log show --last 1m --style compact --predicate 'process == "RecapLaps"' | grep -v -i "network\|coreaudio" | tail -15 | cut -c1-300
ls -t ~/Library/Logs/DiagnosticReports | head -3
