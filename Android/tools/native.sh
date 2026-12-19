#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD"
repo="$(cd .. && pwd)"
mkdir -p "$app/build"
native="$(mktemp -d "$app/build/command.XXXXXXXX")"
trap 'rm -rf -- "$native"' EXIT
cp "$repo"/CommandSDK/*.go "$repo/CommandSDK/go.mod" "$repo/CommandSDK/go.sum" "$native/"
cp "$app/CommandSDK/bridge_android.c" "$native/"
cp "$repo"/Tests/*_test.go "$native/"
# The same Tesla SDK and contract tests run with Android's key metadata.
# No source in the Apple targets is changed.
cd "$native"
python3 - <<'END'
from pathlib import Path
for name in ("monitor_offer.go", "Monitor_test.go"):
    path = Path(name)
    source = path.read_text()
    if "KEY_FORM_FACTOR_IOS_DEVICE" not in source:
        raise SystemExit("Check upstream key metadata")
    path.write_text(source.replace("KEY_FORM_FACTOR_IOS_DEVICE", "KEY_FORM_FACTOR_ANDROID_DEVICE"))
END
go mod download
go mod verify
# Same disposable fixture module as Build/command-test, with Android metadata.
# Go restricts the official in-memory vehicle fixture to the SDK's module path.
mkdir fixture
cp go.mod go.sum adapter.go nearby.go projection.go appearance.go monitor_offer.go local_action.go *_test.go fixture/
(
    cd fixture
    go mod edit -module=github.com/teslamotors/vehicle-command/voltlaneandroidfixture
    go test -mod=readonly -count=1 -timeout 60s -v .
)
ndk="$(printenv ANDROID_NDK_HOME || true)"
if [ -z "$ndk" ]; then ndk="$ANDROID_HOME/ndk/29.0.14206865"; fi
case "$(uname -s)" in Darwin) host=darwin-x86_64;;Linux)host=linux-x86_64;;*)echo 'Use macOS or Linux to build the Go bridge.';exit 1;;esac
bin="$ndk/toolchains/llvm/prebuilt/$host/bin"
export CGO_ENABLED=1 GOOS=android
out="$app/app/src/main/jniLibs"
for abi in arm64-v8a x86_64;do
 case "$abi" in arm64-v8a) export GOARCH=arm64; triple=aarch64-linux-android;;x86_64)export GOARCH=amd64;triple=x86_64-linux-android;;esac
 export CC="$bin/$triple"26-clang
 test -x "$CC"
 mkdir -p "$out/$abi"
 dst="$out/$abi/liblane.so"
 go build -p 4 -mod=readonly -buildvcs=false -buildmode=c-shared -trimpath -ldflags '-s -w -buildid= -extldflags=-Wl,-z,max-page-size=16384' -o "$dst" .
 rm -f "$out/$abi/liblane.h"
 "$bin/llvm-readelf" -l "$dst" | grep LOAD
 count="$("$bin/llvm-nm" -D --defined-only "$dst" | grep -c Java_io_github_oopsitslucy_voltlane_RadioNative_)"
 test "$count" = 5
 echo "$abi ready"
done
