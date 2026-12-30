#!/usr/bin/env bash
# Makes Jonas's own voice model from Kokoro v1.0 (Apache 2.0) and checks it. Not kept in the repo: it's 326 MB. Run from the repo's root.
set -euo pipefail
here="$(pwd)"; out="$here/RecapLaps/Resources/JonasVoice"; work="$(mktemp -d)"
mkdir -p "$work/jonas-voice"; cp scripts/voice/make_model.py "$work/jonas-voice/"
curl -fsSL -o "$work/kokoro-v1.0.onnx" https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/kokoro-v1.0.onnx
sum() { (sha256sum "$1" 2>/dev/null || shasum -a 256 "$1") | cut -d' ' -f1; }
[ "$(sum "$work/kokoro-v1.0.onnx")" = 7d5df8ecf7d4b1878015a32686053fd0eebe2bc377234608764cc0ef3636a6c5 ] || { echo "Kokoro's file isn't the one expected"; exit 1; }
python3 -m venv "$work/env"; "$work/env/bin/pip" -q install onnx==1.24.0 numpy==2.5.3 protobuf==7.36.1 ml_dtypes==0.7.0
(cd "$work/jonas-voice" && "$work/env/bin/python" make_model.py)
[ "$(sum "$work/kokoro-jonas.onnx")" = 0adcb45f2bc0e19be58f77aa8f336df83566f3c7ccda39ac35d8e63819a2d4ae ] || { echo "The voice model isn't the one expected"; exit 1; }
mv "$work/kokoro-jonas.onnx" "$out/"; ls -la "$out"
