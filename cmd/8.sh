export LANG=en_US.UTF-8
ph() { osascript -e "tell application \"System Events\" to tell process \"Simulator\" to perform action \"AXRaise\" of (first window whose name contains \"$1\")" >/dev/null; sleep 1; }
P=$(xcrun simctl launch --wait-for-debugger $UDID com.grahamdeno.recaplaps -demo -demoScreen home | awk '{print $2}'); echo pid $P
nohup lldb -p $P --batch -o "continue" -k "bt" -k "quit" > /tmp/lldb.log 2>&1 &
sleep 25; ph CarPlay; cliclick c:507,266
for i in 1 2 3; do sleep 5; xcrun simctl io $UDID screenshot --display=external $O/8$i.png 2>/dev/null; done
tail -60 /tmp/lldb.log | cut -c1-260
