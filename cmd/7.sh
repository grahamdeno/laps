export LANG=en_US.UTF-8
ph() { osascript -e "tell application \"System Events\" to tell process \"Simulator\" to perform action \"AXRaise\" of (first window whose name contains \"$1\")" >/dev/null; sleep 1; }
P=$(xcrun simctl launch -w $UDID com.grahamdeno.recaplaps -demo -demoScreen home | awk '{print $2}')
nohup lldb -p $P --batch -o "continue" -k "bt" -k "quit" > /tmp/lldb.log 2>&1 &
sleep 25; ph CarPlay; cliclick c:507,266
for i in 1 2 3; do sleep 5; xcrun simctl io $UDID screenshot --display=external $O/7$i.png 2>/dev/null; done
xcrun simctl io $UDID screenshot $O/7p.png 2>/dev/null; sips -Z 900 $O/7p.png >/dev/null
cp /tmp/lldb.log $O/7lldb.txt; tail -60 /tmp/lldb.log | cut -c1-260
