#!/usr/bin/env bash
# Builds espeak-ng 1.52.0 for iPhone, iPad and Mac (GPL 3): the voice kit's own guess for a word that's on no list. Run on a Mac from the repo's root, before xcodegen.
# Only the part that turns letters into sounds is used, with British English's data. It reaches nothing.
# GPL: this build is only for the product owner's own devices. Before anyone else gets the app, take this out and use another WordGuesser (Services/WordGuess.swift).
set -euo pipefail
root="$(pwd)"; work="$(mktemp -d)"; voice="$root/RecapLaps/Resources/JonasVoice"
sum() { (sha256sum "$1" 2>/dev/null || shasum -a 256 "$1") | cut -d' ' -f1; }
get() { curl -fsSL --retry 6 --retry-all-errors --retry-delay 5 --connect-timeout 20 -o "$1" "$2"; [ "$(sum "$1")" = "$3" ] || { echo "$1 isn't the one expected"; exit 1; }; }
get "$work/src.tgz" https://github.com/espeak-ng/espeak-ng/archive/refs/tags/1.52.0.tar.gz bb4338102ff3b49a81423da8a1a158b420124b055b60fa76cfb4b18677130a23
tar xzf "$work/src.tgz" -C "$work"; src="$work/espeak-ng-1.52.0/src"
# The data is the kit's own, from the same Python package (espeakng_loader 0.2.4). It's the same on every computer.
get "$work/data.whl" https://files.pythonhosted.org/packages/de/1e/25ec5ab07528c0fbb215a61800a38eca05c8a99445515a02d7fa5debcb32/espeakng_loader-0.2.4-py3-none-manylinux_2_17_x86_64.manylinux2014_x86_64.whl 08721baf27d13d461f6be6eed9a65277e70d68234ff484fd8b9897b222cdcb6d
unzip -q "$work/data.whl" "espeakng_loader/espeak-ng-data/*" -d "$work"; from="$work/espeakng_loader/espeak-ng-data"
rm -rf "$voice/guess"; mkdir -p "$voice/guess/espeak-ng-data/lang"
for f in phondata phonindex phontab intonations en_dict; do cp "$from/$f" "$voice/guess/espeak-ng-data/"; done
cp "$from/lang/gmw/en" "$voice/guess/espeak-ng-data/lang/en"

mkdir "$work/cfg"
printf '#define PACKAGE_VERSION "1.52.0"\n#define HAVE_MKSTEMP 1\n#define USE_KLATT 0\n#define USE_SPEECHPLAYER 0\n#define USE_MBROLA 0\n#define USE_ASYNC 0\n#define USE_LIBSONIC 0\n#define USE_LIBPCAUDIO 0\n' > "$work/cfg/config.h"
# Apple has these under other names.
printf '#include <libkern/OSByteOrder.h>\n#ifndef le16toh\n#define le16toh(x) OSSwapLittleToHostInt16(x)\n#define le32toh(x) OSSwapLittleToHostInt32(x)\n#define htole16(x) OSSwapHostToLittleInt16(x)\n#define htole32(x) OSSwapHostToLittleInt32(x)\n#endif\n' >> "$work/cfg/config.h"
# The Mac's tools have no endian.h of their own; the iPhone's do.
mkdir "$work/maconly"; printf '#include <machine/endian.h>\n' > "$work/maconly/endian.h"
main="common mnemonics error ieee80 compiledata compiledict dictionary encoding intonation langopts numbers phoneme phonemelist readclause setlengths soundicon spect ssml synthdata synthesize tr_languages translate translateword voices wavegen speech espeak_api"
build() { # sdk arch target out
  local d="$work/$1-$2"; mkdir -p "$d"
  local cc=(xcrun --sdk "$1" clang -arch "$2" -target "$3" -O2 -fwrapv -w -c)
  if [ "$1" = macosx ]; then cc+=(-I"$work/maconly"); fi
  # The app's own folder has a long name, so there's room for it (N_PATH_HOME).
  for f in $main; do "${cc[@]}" -I"$work/cfg" -I"$src/include" -I"$src/ucd-tools/src/include" -I"$src/libespeak-ng" -DLIBESPEAK_NG_EXPORT=1 -DN_PATH_HOME=1024 -DPATH_ESPEAK_DATA='""' "$src/libespeak-ng/$f.c" -o "$d/$f.o"; done
  for f in case categories ctype proplist scripts tostring; do "${cc[@]}" -I"$src/ucd-tools/src/include" "$src/ucd-tools/src/$f.c" -o "$d/ucd_$f.o"; done
  xcrun libtool -static -no_warning_for_no_symbols -o "$4" "$d"/*.o
}
mkdir "$work/phone" "$work/sim" "$work/mac" "$work/inc"; mkdir "$work/inc/espeak-ng"; cp "$src/include/espeak-ng/speak_lib.h" "$work/inc/espeak-ng/"
build iphoneos arm64 arm64-apple-ios18.0 "$work/phone/libespeak.a"
build iphonesimulator arm64 arm64-apple-ios18.0-simulator "$work/sim-arm.a"
build iphonesimulator x86_64 x86_64-apple-ios18.0-simulator "$work/sim-x86.a"
xcrun lipo -create "$work/sim-arm.a" "$work/sim-x86.a" -output "$work/sim/libespeak.a"
build macosx arm64 arm64-apple-macos15.0 "$work/mac-arm.a"
build macosx x86_64 x86_64-apple-macos15.0 "$work/mac-x86.a"
xcrun lipo -create "$work/mac-arm.a" "$work/mac-x86.a" -output "$work/mac/libespeak.a"
mkdir -p "$root/Vendor"; rm -rf "$root/Vendor/espeak.xcframework"
xcodebuild -create-xcframework -library "$work/phone/libespeak.a" -headers "$work/inc" -library "$work/sim/libespeak.a" -headers "$work/inc" -library "$work/mac/libespeak.a" -headers "$work/inc" -output "$root/Vendor/espeak.xcframework"
ls -la "$voice/guess/espeak-ng-data"
