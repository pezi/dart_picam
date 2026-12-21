#!/usr/bin/env bash
# Run on an idle ARM Linux target with g++, libjpeg-dev and Python 3.
set -eu
case "${1:-}" in
    ""|--shared) ;;
    *) echo "Usage: $0 [--shared]" >&2; exit 2 ;;
esac
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
variants=(release tune native lto both)
for v in "${variants[@]}"; do
    flags=()
    case "$v" in
        tune) flags=(-mtune=native);;
        native) flags=(-mcpu=native);;
        lto) flags=(-flto);;
        both) flags=(-mcpu=native -flto);;
    esac
    echo "Building $v ${flags[*]}"
    compiler=("${CXX:-c++}" -std=c++20 -O3 -DNDEBUG)
    if [[ ${1:-} == --shared ]]; then
        # Keep the caller outside the LTO unit. Export both converters for the test.
        "${compiler[@]}" -fPIC "${flags[@]}" -shared src/{soft_frame,yuv_convert}.cpp \
            -ljpeg -o "$tmp/$v.so"
        "${compiler[@]}" -Isrc tools/bench_convert.cpp "$tmp/$v.so" -o "$tmp/$v"
    else
        "${compiler[@]}" -fPIC -fvisibility=hidden -fvisibility-inlines-hidden \
            "${flags[@]}" -Isrc tools/bench_convert.cpp src/{soft_frame,yuv_convert}.cpp -ljpeg -o "$tmp/$v"
    fi
done
for round in {0..4}; do
    for i in "${!variants[@]}"; do
        v=${variants[(i+round)%${#variants[@]}]}
        "$tmp/$v" > "$tmp/$v.$round"
    done
done
python3 - "$tmp" "${variants[@]}" <<'PY'
import statistics, sys
from pathlib import Path
checks = {}
for variant in sys.argv[2:]:
    results = {}
    for run in range(5):
        for line in (Path(sys.argv[1]) / f'{variant}.{run}').read_text().splitlines():
            name, ms, checksum = line.split()
            if checks.setdefault(name, checksum) != checksum:
                sys.exit(f'Pixel checksum mismatch in {variant} {name}')
            results.setdefault(name, []).append(float(ms))
    for name, times in results.items():
        print(f'{variant:8} {name:10} {statistics.median(times):6.3f} ms '
              f'[{min(times):.3f}, {max(times):.3f}]')
PY
