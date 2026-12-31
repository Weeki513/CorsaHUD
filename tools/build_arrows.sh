#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
x86_64-w64-mingw32-gcc -std=c11 -Os -Wall -Wextra -Werror -static -s -Wl,--no-insert-timestamp \
 tools/pit_arrows.c -o "${1:-src/CorsaHUD/CHPit.exe}" -luser32
