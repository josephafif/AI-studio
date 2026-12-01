#!/bin/sh
# Bygger motorn för Windows (mobil/engine/windows/lmengine.dll) med mingw-w64 på Linux.
# OpenMP länkas statiskt, så DLL:en behöver bara Windows egna systembibliotek (KERNEL32, msvcrt).
# Grafikkortet (Vulkan, mobil/engine/lmvulkan.c) laddas när programmet körs (vulkan-1.dll följer med
# grafikdrivrutinen), så DLL:en kräver inget extra; bara Vulkans headerfiler behövs när den byggs.
#   sudo apt-get install gcc-mingw-w64-x86-64-win32 libvulkan-dev
set -e
cd "$(dirname "$0")/.."
inc=$(mktemp -d)
trap 'rm -rf "$inc"' EXIT
cp -r /usr/include/vulkan /usr/include/vk_video "$inc"/
x86_64-w64-mingw32-gcc-win32 -O3 -march=x86-64-v2 -mtune=generic -fopenmp -shared -static -Wall -DLM_VULKAN -I"$inc" \
  -o mobil/engine/windows/lmengine.dll mobil/engine/lmengine.c -lm
x86_64-w64-mingw32-strip mobil/engine/windows/lmengine.dll
x86_64-w64-mingw32-objdump -p mobil/engine/windows/lmengine.dll | grep "DLL Name"
cat mobil/engine/lmengine.c mobil/engine/lmvulkan.c mobil/engine/lmvulkan_spv.h | tr -d "\r" | sha256sum | cut -c1-16 > mobil/engine/windows/kalla.sha
echo "klart: mobil/engine/windows/lmengine.dll"
