xcrun simctl spawn $UDID launchctl list | grep -i recap
find ~/Library/Logs /Library/Logs "$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data/Library/Logs" -name "*ecap*" -mmin -20 2>/dev/null | head
xcrun simctl spawn $UDID log show --last 8m --style compact --predicate 'eventMessage CONTAINS "19206" OR (process == "RecapLaps" AND messageType >= error)' 2>/dev/null | grep -i "exit\|crash\|terminat\|fault\|exception\|assert" | tail -12 | cut -c1-500
