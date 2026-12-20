#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$root/build"
"$root/magc" "$root/engine3d/main.mg" -o "$root/build/engine3d_studio"
"$root/magc" "$root/apps/engine3d_demo/main.mg" -o "$root/build/engine3d_demo"
"$root/magc" "$root/apps/my_game/main.mg" -o "$root/build/my_game"
