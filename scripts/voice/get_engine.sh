#!/usr/bin/env bash
# Fetches ONNX Runtime for iPhone, iPad and Mac (MIT) from Microsoft's own NuGet package, checks it, and puts it in Vendor/. Run on a Mac from the repo's root, before xcodegen.
# Microsoft took down its Swift package in 2026; copies hosted by others are not used.
set -euo pipefail
version=1.20.0
want="${ENGINE_SHA256:-$(cat scripts/voice/engine.sha256 2>/dev/null || true)}"
work="$(mktemp -d)"
curl -fsSL --retry 6 --retry-all-errors --retry-delay 5 --connect-timeout 20 --speed-limit 50000 --speed-time 30 -o "$work/ort.nupkg" "https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/$version/microsoft.ml.onnxruntime.$version.nupkg"
got="$(shasum -a 256 "$work/ort.nupkg" | cut -d' ' -f1)"
echo "ENGINE|sha256|$got"
if [ -n "$want" ]; then [ "$got" = "$want" ] || { echo "The engine isn't the one expected"; exit 1; }
else
  # No checksum kept yet: Microsoft's signature on the package has to hold.
  dotnet nuget verify "$work/ort.nupkg" --all -v n | tee "$work/verify.txt" | sed 's/^/ENGINE|/'
  grep -q "Successfully verified" "$work/verify.txt" && grep -q "Microsoft Corporation" "$work/verify.txt"
fi
(cd "$work" && unzip -q ort.nupkg -d pkg && find pkg/runtimes -maxdepth 3 | grep -i ios | sed 's/^/ENGINE|/' || true)
zip="$(find "$work/pkg/runtimes" -name 'onnxruntime.xcframework.zip' | head -1)"
if [ -n "$zip" ]; then (cd "$work" && unzip -q "$zip" -d ios); fi
frame="$(find "$work" -type d -name 'onnxruntime.xcframework' | head -1)"
[ -n "$frame" ] || { echo "No iPhone engine in the package"; exit 1; }
rm -rf Vendor/onnxruntime.xcframework; mkdir -p Vendor; mv "$frame" Vendor/
find Vendor/onnxruntime.xcframework -maxdepth 3 | sed 's/^/ENGINE|/'

# The Mac's (0.72): one library for Apple and Intel chips, named so the app finds it in its own Frameworks folder.
mkdir -p "$work/mac/inc/onnxruntime"
cp "$work"/pkg/build/native/include/*.h "$work/mac/inc/onnxruntime/"
lipo -create "$work/pkg/runtimes/osx-arm64/native/libonnxruntime.dylib" "$work/pkg/runtimes/osx-x64/native/libonnxruntime.dylib" -output "$work/mac/libonnxruntime.dylib"
install_name_tool -id @rpath/libonnxruntime.dylib "$work/mac/libonnxruntime.dylib" 2>/dev/null
codesign --force --sign - "$work/mac/libonnxruntime.dylib"
rm -rf Vendor/onnxruntime-mac.xcframework
xcodebuild -create-xcframework -library "$work/mac/libonnxruntime.dylib" -headers "$work/mac/inc" -output Vendor/onnxruntime-mac.xcframework
lipo -info "$work/mac/libonnxruntime.dylib" | sed 's/^/ENGINE|/'
