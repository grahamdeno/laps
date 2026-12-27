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
car() { local X=$((432+$1*494/1000)) Y=$((120+$2*500/1000)); cliclick m:$X,$Y w:200 dd:$X,$Y w:150 du:$X,$Y; }
fresh() { menu Disabled; sleep 3; menu CarPlay; sleep 8; place; }
defaults write com.apple.CrashReporter DialogType none
F=$(find ~/Library/Logs /Library/Logs /private/var/root/Library/Logs /tmp -name "*ecapLaps*.ips" 2>/dev/null | head -1); [ -z "$F" ] && F=$(sudo find / -name "RecapLaps*.ips" -not -path "/System/Volumes/*" 2>/dev/null | head -1); echo "$F"
cliclick c:453,323; sleep 1; ls -la ~/Library/Logs/DiagnosticReports | head
[ -n "$F" ] && sudo cat "$F" > /tmp/c.ips && python3 - <<'P'
import json
t=open('/tmp/c.ips').read(); h,b=t.split('\n',1); d=json.loads(b)
print(d.get('exception'),d.get('termination'),d.get('asi'))
im=d['usedImages']
def p(fs):
    for f in fs[:26]: print(' ',im[f['imageIndex']].get('name'),(f.get('symbol') or '')[:150],f.get('sourceFile'),f.get('sourceLine'))
if d.get('lastExceptionBacktrace'): print('EX'); p(d['lastExceptionBacktrace'])
for th in d['threads']:
    if th.get('triggered'): print('TH',th.get('queue'),th.get('name')); p(th['frames'])
P
