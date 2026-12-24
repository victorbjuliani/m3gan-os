#!/bin/bash
# Testa o assinar.sh num Mac, com um certificado descartável e cópias alteradas do app.
# Uso: ensaio.sh <app compilado> [declarações]
set -euo pipefail
original=$(cd "$1" && pwd)
declaracoes=
[ -z "${2:-}" ] || declaracoes=$(cd "$(dirname "$2")" && pwd)/$(basename "$2")
assinar=$(cd "$(dirname "$0")" && pwd)/assinar.sh
programa=$(basename "$original" .app)
nome=$programa.app
identificador=$(plutil -extract CFBundleIdentifier raw "$original/Contents/Info.plist")
pasta=$(mktemp -d)
trap 'rm -rf "$pasta"' EXIT
cd "$pasta"
[ -z "$declaracoes" ] || cp "$declaracoes" declaracoes

for quem in dono outro; do
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 2 \
    -config "$(dirname "$assinar")/certificado.cnf" -keyout "$quem.key" -out "$quem.pem" 2>req.log || { cat req.log && exit 1; }
done

# Uma cópia nova do app em $pasta/caso, pronta para ser alterada.
copiar() {
  rm -rf caso pacote.zip saida.zip
  mkdir caso
  ditto "$original" "caso/$nome"
}
empacotar() { ditto -c -k --norsrc --keepParent "caso/$nome" pacote.zip; }
assinar() {
  CHAVE_DE_ASSINATURA=$(cat "${chave:-dono}.key") "$assinar" pacote.zip \
    "${sha256:-$(shasum -a 256 pacote.zip | cut -d ' ' -f 1)}" "$programa" "$identificador" dono.pem saida.zip ${declaracoes:+declaracoes}
}
recusar() {
  if assinar >log 2>&1; then
    echo "FALHOU: assinou com $1" && exit 1
  fi
  grep -qF "$2" log || { echo "FALHOU: $1 parou por outro motivo:" && cat log && exit 1; }
  [ ! -e saida.zip ] || { echo "FALHOU: $1 deixou um pacote" && exit 1; }
  echo "ok: recusa $1"
}

json() { local dados; dados=$(cat); [ -z "$dados" ] || plutil -convert json -o - - <<<"$dados"; }

# O macOS guarda as permissões pelo requisito da assinatura. Se ele mudar, pede todas de novo.
requisito=
for versao in 1.0 2.0; do
  copiar
  plutil -replace CFBundleShortVersionString -string "$versao" "caso/$nome/Contents/Info.plist"
  empacotar
  assinar
  ditto -x -k saida.zip "assinado-$versao"
  test -x "assinado-$versao/$nome/Contents/MacOS/$programa"
  codesign --verify --strict "assinado-$versao/$nome"
  marcas=$(codesign -dv "assinado-$versao/$nome" 2>&1 | sed -n 's/.*flags=[^(]*(\(.*\)) .*/\1/p')
  [ "$marcas" = library-validation,runtime ] || { echo "FALHOU: a assinatura saiu com $marcas" && exit 1; }
  declarou=$(codesign -d --entitlements - --xml "assinado-$versao/$nome" 2>/dev/null)
  [ "$(json <<<"$declarou")" = "$([ -z "$declaracoes" ] || json <"$declaracoes")" ] ||
    { echo "FALHOU: a assinatura declara outra coisa: $declarou" && exit 1; }
  atual=$(codesign -d -r- "assinado-$versao/$nome" 2>/dev/null)
  [ "${requisito:=$atual}" = "$atual" ] || { echo "FALHOU: a versão $versao mudou de identidade" && exit 1; }
done
digital=$(/usr/bin/openssl x509 -in dono.pem -noout -fingerprint -sha1 | sed 's/.*=//; s/://g' | tr A-F a-f)
[ "$requisito" = "designated => identifier \"$identificador\" and certificate leaf = H\"$digital\"" ] ||
  { echo "FALHOU: o requisito não está preso ao certificado: $requisito" && exit 1; }
echo "ok: duas versões com o mesmo requisito, preso ao certificado"
if security list-keychains -d user | grep -q assinatura; then echo "FALHOU: o chaveiro da assinatura ficou no Mac" && exit 1; fi

copiar && empacotar
sha256=$(printf '0%.0s' {1..64}) recusar "outro SHA-256" "não é o que a compilação entregou"
chave=outro recusar "a chave de outro certificado" "a chave não é a do certificado"
copiar && touch "caso/$nome/Contents/MacOS/extra" && empacotar
recusar "um arquivo a mais" "arquivos fora da lista"
copiar && rm "caso/$nome/Contents/Info.plist" && ln -s "$original/Contents/Info.plist" "caso/$nome/Contents/" && empacotar
recusar "um link para fora" "tem um link ou não abre"
copiar && rm "caso/$nome/Contents/Info.plist" && ln -s "MacOS/$programa" "caso/$nome/Contents/Info.plist" && empacotar
recusar "um link para dentro" "tem um link ou não abre"
copiar && mkdir "caso/$nome/Contents/vazia" && empacotar
recusar "uma pasta a mais" "arquivos fora da lista"
copiar && empacotar && touch .oculto && zip -q pacote.zip .oculto
recusar "um arquivo fora do app" "arquivos fora da lista"
# A conferência vem depois de abrir o zip. Por isso, abrir não pode escrever fora da pasta.
copiar && mkdir fora && empacotar && python3 - "$PWD/fora" <<'FIM'
import sys, zipfile
fora = sys.argv[1]
with zipfile.ZipFile("pacote.zip", "a") as pacote:
    atalho = zipfile.ZipInfo("atalho")
    atalho.create_system, atalho.external_attr = 3, 0o120777 << 16
    pacote.writestr(atalho, fora)
    for nome in ("atalho/escapou", "../../escapou", fora + "/escapou"):
        pacote.writestr(nome, "escapou")
FIM
recusar "um zip que tenta escrever fora da pasta" "assinar: o pacote tem"
[ -z "$(ls -A fora)" ] && [ ! -e "$(dirname "$pasta")/escapou" ] || { echo "FALHOU: o zip escreveu fora da pasta" && exit 1; }
echo "ok: abrir o zip não escreve fora da pasta"
# Uma entrada que o zip traz, mas não põe na lista dele, não pode chegar ao pacote assinado.
copiar && empacotar && python3 - "$nome/Contents/escondido" <<'FIM'
import struct, sys, zlib
nome, dado = sys.argv[1].encode(), b"escondido"
zip_ = open("pacote.zip", "rb").read()
fim = zip_.rindex(b"PK\5\6")
lista = struct.unpack("<I", zip_[fim + 16 : fim + 20])[0]
entrada = struct.pack("<4s5H3I2H", b"PK\3\4", 20, 0, 0, 0, 33, zlib.crc32(dado), len(dado), len(dado), len(nome), 0)
entrada += nome + dado
final = zip_[lista:fim] + zip_[fim : fim + 16] + struct.pack("<I", lista + len(entrada)) + zip_[fim + 20 :]
open("pacote.zip", "wb").write(zip_[:lista] + entrada + final)
FIM
assinar
ditto -x -k saida.zip aberto
[ -z "$(find aberto -name escondido)" ] || { echo "FALHOU: a entrada escondida foi assinada" && exit 1; }
echo "ok: uma entrada fora da lista do zip não chega ao pacote"
copiar && plutil -replace CFBundleIdentifier -string outro.app "caso/$nome/Contents/Info.plist" && empacotar
recusar "outro identificador" "o identificador do app não é"
copiar && lipo /usr/bin/true -thin x86_64 -output intel
lipo -create "$original/Contents/MacOS/$programa" intel -output "caso/$nome/Contents/MacOS/$programa"
empacotar
recusar "um programa que também tem Intel" "não é só para chip Apple"
# As chaves falsas são montadas aqui para a busca do GitHub não as confundir com as de verdade.
zeros=$(printf '0%.0s' {1..36})
for falsa in "sk-ant-""api03-0000" "AI""za${zeros:1}" "ghp_""$zeros" "github_""pat_$zeros" "AK""IA${zeros:20}" \
  "-----BEGIN PRIVATE ""KEY-----"; do
  copiar && plutil -replace CFBundleName -string "$falsa" "caso/$nome/Contents/Info.plist" && empacotar
  recusar "um segredo no Info.plist (${falsa:0:6})" "parece conter um segredo"
  copiar && printf '%s' "$falsa" >>"caso/$nome/Contents/MacOS/$programa" && empacotar
  recusar "um segredo no programa (${falsa:0:6})" "parece conter um segredo"
done
head -c 41943041 /dev/urandom >pacote.zip
recusar "um pacote de mais de 40 MB" "passa de 40 MB"
