#!/usr/bin/env bash
# Kompilerar motorns GPU-program (mobil/engine/shaders/*.comp, GLSL) till SPIR-V och lägger dem som
# C-tabeller i mobil/engine/lmvulkan_spv.h, så att Android-, Windows- och Linuxbyggena inte behöver glslang.
#   sudo apt-get install glslang-tools
set -euo pipefail
cd "$(dirname "$0")/../mobil/engine"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for f in shaders/*.comp; do
  glslangValidator -V --target-env vulkan1.2 -o "$tmp/$(basename "${f%.comp}").spv" "$f" >/dev/null
done
python3 - "$tmp" > lmvulkan_spv.h <<'PY'
import struct, sys, pathlib
print("/* Genererad av tools/bygg_shaders.sh ur mobil/engine/shaders (GLSL) – ändra inte för hand. */")
for p in sorted(pathlib.Path(sys.argv[1]).glob("*.spv")):
    b = p.read_bytes()
    w = struct.unpack(f"<{len(b) // 4}I", b)
    print(f"static const uint32_t spv_{p.stem}[{len(w)}] = {{")
    for i in range(0, len(w), 8):
        print("    " + ", ".join(f"0x{x:08x}" for x in w[i:i + 8]) + ",")
    print("};")
PY
echo "klart: mobil/engine/lmvulkan_spv.h"
