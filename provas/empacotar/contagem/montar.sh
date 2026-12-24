#!/bin/bash
# Compila e monta ContarJanela.app para a arquitetura pedida. Mostra a pasta do app no fim.
set -euo pipefail
aqui=$(cd "$(dirname "$0")" && pwd)
cd "$aqui/../../../provas/controle"
swift build -c release --arch "$1" --product ContarJanela >&2
app=.build/$1/ContarJanela.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$aqui/Info.plist" "$app/Contents/"
cp "$(swift build -c release --arch "$1" --show-bin-path)/ContarJanela" "$app/Contents/MacOS/"
codesign --force --options runtime,library --sign - "$app" >&2
echo "$PWD/$app"
