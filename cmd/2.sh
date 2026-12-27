export LANG=en_US.UTF-8
xcrun simctl io $UDID screenshot --type=png $O/2phone.png; sips -Z 900 $O/2phone.png >/dev/null
W=$(dirname $(dirname $(dirname $(dirname $(dirname $APP))))); echo $W; ls $W
cliclick c:768,87; sleep 3; xcrun simctl io $UDID screenshot --display=external $O/2more.png
xcrun simctl help privacy | grep -A25 "service"
nproc 2>/dev/null; sysctl -n hw.ncpu
