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
# A assinatura não deixa outro programa pôr código dentro do app e usar o microfone dele. Com ela, o
# macOS só libera o microfone se o app o declarar.
codesign --force --options runtime,library --entitlements microfone.entitlements --sign "${ASSINATURA:--}" "$app"
echo "$PWD/$app"
