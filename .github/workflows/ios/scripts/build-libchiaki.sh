#!/usr/bin/env bash
# Build libchiaki.a cho iOS.  Yêu cầu: brew install cmake protobuf python3 xcodegen ; pip3 install protobuf grpcio-tools
set -euo pipefail
TARGET="${1:-device}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PREFIX="$ROOT/build/ios-deps-$TARGET/prefix"
OUT="$ROOT/build/ios-chiaki-$TARGET"

if [ ! -f "$ROOT/third-party/nanopb/generator/nanopb_generator.py" ]; then
	echo "Thiếu third-party/nanopb (và jerasure, gf-complete, curl). Hãy lấy mã lõi chiaki-ng kèm submodule trước." >&2
	exit 1
fi

# Python dùng cho nanopb_generator.py: ưu tiên $PYTHON_BIN, nếu không thì python3 trong PATH.
PYTHON_BIN="${PYTHON_BIN:-$(command -v python3)}"
if ! "$PYTHON_BIN" -c "import google.protobuf" 2>/dev/null; then
	echo "Python $PYTHON_BIN chưa có module protobuf. Chạy: $PYTHON_BIN -m pip install protobuf grpcio-tools" >&2
	exit 1
fi

if [ "$TARGET" = "device" ]; then SDK=iphoneos; else SDK=iphonesimulator; fi
# --fresh: bỏ cache cũ để CMake không giữ lại đường dẫn Python sai
cmake --fresh -S "$ROOT/ios" -B "$OUT" -G Xcode \
	-DPython3_EXECUTABLE="$PYTHON_BIN" -DPython3_FIND_STRATEGY=LOCATION \
	-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=$SDK -DCMAKE_OSX_ARCHITECTURES=arm64 \
	-DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 -DCHIAKI_IOS_DEPS="$PREFIX"
cmake --build "$OUT" --config Release --target chiaki -- -sdk $SDK CODE_SIGNING_ALLOWED=NO
mkdir -p "$PREFIX/lib"
find "$OUT" -name 'libchiaki.a' -path '*Release*' -exec cp {} "$PREFIX/lib/libchiaki.a" \;
echo "OK: $PREFIX/lib/libchiaki.a"
