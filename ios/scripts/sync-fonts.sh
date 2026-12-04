#!/bin/bash
# Rebuilds Pokemux/Fonts from the web client's vendored symbol fonts, so both clients draw symbols with the same faces.
# Usage: scripts/sync-fonts.sh [POKEMUX_REPO]. Needs uv.
set -euo pipefail
cd "$(dirname "$0")/.."
web="${1:-$HOME/code/pokemux}" out=Pokemux/Fonts work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# PokemuxMarks is inlined in index.html as base64; the other faces are files, cut to the code points index.html gives them.
python3 -I -c '
import re, base64, sys
html = open(sys.argv[1]).read()
match = re.search(r"font-family:PokemuxMarks;src:url\(.data:font/ttf;base64,([A-Za-z0-9+/=]+)", html)
if not match: sys.exit("PokemuxMarks not found in index.html")
open(sys.argv[2], "wb").write(base64.b64decode(match.group(1)))' "$web/index.html" "$work/PokemuxMarks.ttf"
uvx --from fonttools --with brotli pyftsubset "$web/vendor/nerd/SymbolsNerdFontMono-v3.5.1.woff2" --unicodes="U+E000-F8FF,U+F0000-FFFFD" \
  --flavor= --layout-features='*' --notdef-outline --output-file="$work/PokemuxNerd.ttf"
uvx --from fonttools pyftsubset "$web/vendor/powerline/PowerlineSymbols.otf" --unicodes="U+E0A0-E0A2,U+E0B0-E0B3" \
  --layout-features='*' --notdef-outline --output-file="$work/PokemuxPowerline.otf"
cp "$web/vendor/symbols/NotoSansSymbols2-Regular.ttf" "$work/PokemuxSymbols.ttf"

# Marks and Symbols are both named NotoSansSymbols2-Regular; iOS registers fonts by name, so each gets its own.
uvx --from fonttools python - "$work" <<'PY'
import sys
from fontTools.ttLib import TTFont
for name, ext in [("PokemuxMarks", "ttf"), ("PokemuxNerd", "ttf"), ("PokemuxPowerline", "otf"), ("PokemuxSymbols", "ttf")]:
    path = f"{sys.argv[1]}/{name}.{ext}"
    font = TTFont(path)
    for record in list(font["name"].names):
        if record.nameID in (1, 3, 4, 6, 16):
            font["name"].setName(name, record.nameID, record.platformID, record.platEncID, record.langID)
    if "CFF " in font: font["CFF "].cff.fontNames = [name]
    font.save(path)
PY
mkdir -p "$out"
cp "$work"/Pokemux*.* "$out/"
cp "$web/vendor/nerd/LICENSE" "$out/LICENSE-Nerd.txt"
cp "$web/vendor/powerline/LICENSE" "$out/LICENSE-Powerline.txt"
cp "$web/vendor/symbols/LICENSE" "$out/LICENSE-NotoSymbols2.txt"
