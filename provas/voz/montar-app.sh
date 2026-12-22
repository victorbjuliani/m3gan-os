#!/bin/bash
# Compila e monta o app em .build/ProvaVoz.app, só para Mac com chip Apple.
# ASSINATURA recebe o nome de um certificado do Keychain. Sem ela, a assinatura é local,
# e o macOS pede a permissão do microfone de novo a cada compilação.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release --arch arm64 --product ProvaVoz
app=.build/ProvaVoz.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"
cp "$(swift build -c release --arch arm64 --show-bin-path)/ProvaVoz" "$app/Contents/MacOS/"
codesign --force --sign "${ASSINATURA:--}" "$app"
echo "$PWD/$app"
