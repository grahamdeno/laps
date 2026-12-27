export LANG=en_US.UTF-8; W=${APP%%/dd/*}; cd $W; for i in $(seq 1 55); do tail -1 b.log | grep -q finished && break; sleep 2; done; grep "error:" b.log | sort -u | head; tail -2 b.log
xcrun simctl terminate $UDID com.grahamdeno.recaplaps; xcrun simctl install $UDID "$APP"; xcrun simctl privacy $UDID grant microphone com.grahamdeno.recaplaps
xcrun simctl launch $UDID com.grahamdeno.recaplaps -demo -demoScreen home; sleep 5
ph() { osascript -e "tell application \"System Events\" to tell process \"Simulator\" to perform action \"AXRaise\" of (first window whose name contains \"$1\")" >/dev/null; sleep 1; }
ph CarPlay; cliclick c:507,266; sleep 3
xcrun simctl io $UDID screenshot --display=external $O/4a.png 2>/dev/null
ph iOS; cliclick c:560,515; sleep 2; xcrun simctl io $UDID screenshot $O/4p.png 2>/dev/null; sips -Z 900 $O/4p.png >/dev/null
sleep 2; xcrun simctl io $UDID screenshot --display=external $O/4b.png 2>/dev/null
ph CarPlay; cliclick c:815,131; sleep 3; xcrun simctl io $UDID screenshot --display=external $O/4c.png 2>/dev/null
