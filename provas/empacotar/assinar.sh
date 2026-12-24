#!/bin/bash
# Confere o app que a compilação entregou, assina e empacota de novo. Não executa nada do pacote.
# Uso: assinar.sh <pacote.zip> <sha256> <nome do app> <identificador> <certificado.pem> <saida.zip> [declarações]
# As declarações são o arquivo .entitlements do repositório, com o que o app pode pedir ao macOS.
# A chave privada do certificado, em PEM, vem na variável CHAVE_DE_ASSINATURA.
set -euo pipefail
pacote=$1 sha256=$2 app=$3.app identificador=$4 saida=$6
certificado=$(cd "$(dirname "$5")" && pwd)/$(basename "$5")
programa=$app/Contents/MacOS/$3

falhar() {
  echo "assinar: $1" >&2
  exit 1
}

[ "$(shasum -a 256 "$pacote" | cut -d ' ' -f 1)" = "$sha256" ] ||
  falhar "o pacote não é o que a compilação entregou"
[ "$(stat -f %z "$pacote")" -le 41943040 ] || falhar "o pacote passa de 40 MB"

pasta=$(mktemp -d)
chaveiro=$pasta/assinatura.keychain-db
trap 'security delete-keychain "$chaveiro" 2>/dev/null || true; rm -rf "$pasta"' EXIT
raiz=$PWD declaracoes=${7:+$PWD/$7}
unzip -q "$pacote" -d "$pasta/pacote" && cd "$pasta/pacote" && [ -z "$(find . -type l)" ] ||
  falhar "o pacote tem um link ou não abre"
# A conferência olha o que foi extraído, sem confiar no que o zip diz de si. Nada pode sobrar nem faltar.
lista=$(printf '%s\n' . "./$app" "./$app/Contents"{,/Info.plist,/MacOS,/_CodeSignature,/_CodeSignature/CodeResources} "./$programa")
[ "$(find . | sort)" = "$(sort <<<"$lista")" ] || falhar "o pacote tem arquivos fora da lista"
[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = "$identificador" ] ||
  falhar "o identificador do app não é $identificador"
[ "$(lipo -archs "$programa")" = arm64 ] || falhar "o programa não é só para chip Apple"
if grep -rqaE 'sk-ant-[A-Za-z0-9_-]{8}|AIza[A-Za-z0-9_-]{35}|gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{22}|AKIA[A-Z0-9]{16}|PRIVATE KEY-----' "$app"; then
  falhar "o pacote parece conter um segredo"
fi

# O openssl do sistema grava no formato que o chaveiro do macOS aceita. A senha vale só aqui.
senha=$(/usr/bin/openssl rand -hex 24)
/usr/bin/openssl pkcs12 -export -inkey <(printf '%s\n' "$CHAVE_DE_ASSINATURA") -in "$certificado" \
  -passout "pass:$senha" -out "$pasta/identidade.p12" ||
  falhar "a chave não é a do certificado"
unset CHAVE_DE_ASSINATURA
digital=$(/usr/bin/openssl x509 -in "$certificado" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')
security create-keychain -p "$senha" "$chaveiro"
security unlock-keychain -p "$senha" "$chaveiro"
security import "$pasta/identidade.p12" -k "$chaveiro" -P "$senha" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$senha" "$chaveiro" >/dev/null
# O codesign só procura a chave nos chaveiros da lista. Apagar este no fim o tira dela.
security list-keychains -d user | xargs security list-keychains -d user -s "$chaveiro"
# Assinado assim, o macOS não deixa outro programa pôr código dentro do app e usar as permissões dele.
codesign --force --options runtime,library ${declaracoes:+--entitlements "$declaracoes"} --keychain "$chaveiro" --sign "$digital" "$app"
cd "$raiz"
ditto -c -k --norsrc --keepParent "$pasta/pacote/$app" "$saida"
