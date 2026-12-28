#!/bin/bash
set -euo pipefail

output=${1:?pass the output library path}
shift
test "$#" -gt 0
revision=39021c5372df3d311c9968583c60331e03ab097b
source_dir="$(dirname "$output")/tinyasr-$revision"
mkdir -p "$(dirname "$output")"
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
libraries=()
for arch in "$@"; do
    case "$arch" in
        arm64) target=aarch64-apple-darwin ;;
        x86_64) target=x86_64-apple-darwin ;;
        *) echo "error: unsupported TinyASR architecture: $arch" >&2; exit 1 ;;
    esac
    "$cargo" build --manifest-path "$source_dir/Cargo.toml" --target-dir "$source_dir/target" \
        --target "$target" --release --offline --no-default-features --features std,c-api
    archive="$source_dir/target/$target/release/libtinyasr.a"
    library="$source_dir/target/$target/release/libtacet_tinyasr.dylib"
    # Isolate the Rust runtime from other libraries in Tacet.
    # Відокремлюємо середовище виконання Rust від інших бібліотек Tacet.
    xcrun --sdk macosx clang -arch "$arch" -mmacosx-version-min="${MACOSX_DEPLOYMENT_TARGET:-14.0}" \
        -dynamiclib -install_name @rpath/libtacet_tinyasr.dylib \
        -Wl,-force_load,"$archive" -Wl,-dead_strip \
        -Wl,-exported_symbols_list,"$(dirname "$0")/../Configuration/TinyASR/exports.txt" \
        -o "$library"
    libraries+=("$library")
done
xcrun lipo -create "${libraries[@]}" -output "$output"
