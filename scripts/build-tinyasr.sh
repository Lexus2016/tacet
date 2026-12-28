#!/bin/bash
set -euo pipefail

output=${1:?pass the output library path}
shift
test "$#" -gt 0
revision=8bdecc4d2bdd3eb53f3c7961372f8b102ea86dd0
output_dir="$(dirname "$output")"
build_dir="$output_dir"
if [[ "$output_dir" == *.framework ]]; then build_dir="$(dirname "$output_dir")"; fi
source_dir="$build_dir/tinyasr-$revision"
mkdir -p "$output_dir"
if [ ! -f "$source_dir/Cargo.toml" ]; then
    stage=$(mktemp -d "$source_dir.XXXXXXXX")
    trap 'rm -rf "$stage"' EXIT
    git -C "$stage" init --quiet
    git -C "$stage" remote add origin https://github.com/dkaraush/tinyasr.git
    git -C "$stage" config remote.origin.promisor true
    git -C "$stage" config remote.origin.partialclonefilter blob:none
    git -C "$stage" sparse-checkout set src include
    git -C "$stage" fetch --quiet --depth=1 --filter=blob:none origin "$revision"
    git -C "$stage" checkout --quiet --detach "$revision"
    mv "$stage" "$source_dir"
    trap - EXIT
fi
if [ "$(git -C "$source_dir" rev-parse HEAD)" != "$revision" ]; then
    echo "error: unexpected TinyASR source revision" >&2
    exit 1
fi

export PATH="$HOME/.cargo/bin:$PATH"
if ! command -v rustup >/dev/null; then
    echo "error: install Rust using rustup to build TinyASR" >&2
    exit 1
fi

# Use the same toolchain for Cargo and rustc. / Використовуємо той самий набір інструментів для Cargo і rustc.
export RUSTC="$(rustup which --toolchain stable rustc)"
cargo="$(rustup which --toolchain stable cargo)"
platform=${PLATFORM_NAME:-macosx}
libraries=()
for arch in "$@"; do
    case "$platform:$arch" in
        macosx:arm64) target=aarch64-apple-darwin ;;
        macosx:x86_64) target=x86_64-apple-darwin ;;
        iphoneos:arm64) target=aarch64-apple-ios ;;
        iphonesimulator:arm64) target=aarch64-apple-ios-sim ;;
        iphonesimulator:x86_64) target=x86_64-apple-ios ;;
        *) echo "error: unsupported TinyASR target: $platform/$arch" >&2; exit 1 ;;
    esac
    "$cargo" build --manifest-path "$source_dir/Cargo.toml" --target-dir "$source_dir/target" \
        --target "$target" --release --offline --no-default-features --features std,c-api
    archive="$source_dir/target/$target/release/libtinyasr.a"
    library="$source_dir/target/$target/release/libtacet_tinyasr.dylib"
    case "$platform" in
        macosx)
            deployment=(-arch "$arch" -mmacosx-version-min="${MACOSX_DEPLOYMENT_TARGET:-14.0}")
            install_name=@rpath/libtacet_tinyasr.dylib
            ;;
        iphoneos|iphonesimulator)
            triple="$arch-apple-ios${IPHONEOS_DEPLOYMENT_TARGET:-17.0}"
            if [ "$platform" = iphonesimulator ]; then triple="$triple-simulator"; fi
            deployment=(-target "$triple" -isysroot "$(xcrun --sdk "$platform" --show-sdk-path)")
            install_name=@rpath/TinyASR.framework/TinyASR
            ;;
    esac
    # Isolate the Rust runtime from other libraries in Tacet.
    # Відокремлюємо середовище виконання Rust від інших бібліотек Tacet.
    xcrun --sdk "$platform" clang "${deployment[@]}" \
        -dynamiclib -install_name "$install_name" \
        -Wl,-force_load,"$archive" -Wl,-dead_strip \
        -Wl,-exported_symbols_list,"$(dirname "$0")/../Configuration/TinyASR/exports.txt" \
        -o "$library"
    libraries+=("$library")
done
xcrun lipo -create "${libraries[@]}" -output "$output"
