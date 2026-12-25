#!/bin/sh
# Constrói a parte comum em Rust e gera a ponte que o pacote Swift usa.
#
#   mac/ponte.sh                       para testar nesta máquina
#   mac/ponte.sh aarch64-apple-darwin  a biblioteca final, sem a falha de teste
#
# O que vem depois da máquina vai para o `cargo`. Com `--features prova`, os testes rodam na
# biblioteca compilada como a final.
set -eu
mac=$(cd "$(dirname "$0")" && pwd)
cd "$mac/../nucleo"
# Se um comando travar, a última linha diz qual. Se a máquina da CI travar inteira, o log se perde.
etapa() { echo "$(date -u +%H:%M:%S) ponte.sh: $1"; }

# Só a biblioteca estática: junto da `lib`, que os testes em Rust usam, o LTO não vale. A de
# teste fica sem otimização, para aproveitar o que o `cargo test` já compilou.
if [ $# -gt 0 ]; then
    pasta=target/$1/release
    set -- --release --target "$@"
else
    pasta=target/debug
    set -- --features prova
fi
etapa "compila a biblioteca"
cargo rustc --locked -p ponte --lib --crate-type staticlib "$@"
biblioteca=$pasta/libm3gan_ponte.a

etapa "gera o Swift da ponte"
rm -rf "$mac/Gerado"
mkdir -p "$mac/Gerado/biblioteca" "$mac/Gerado/cabecalho" "$mac/Gerado/swift"
gerar() { cargo run --locked --quiet -p gerador -- "$biblioteca" "$@"; }
gerar "$mac/Gerado/swift" --swift-sources
# O UniFFI gera classes abertas e com um construtor para dublês. Uma filha desta poderia
# entregar um passo que a ponte não liberou, então os dois são fechados aqui.
fonte=$mac/Gerado/swift/m3gan_ponte.swift
sed '/^open class PassoLiberado:/,/^}/{s/^open class/public final class/;s/^open func/public func/;s/^    public init(noHandle/    fileprivate init(noHandle/;}' \
    "$fonte" >"$fonte.novo"
mv "$fonte.novo" "$fonte"
grep -q '^public final class PassoLiberado:' "$fonte"
grep -q '^    fileprivate init(noHandle' "$fonte"
etapa "gera o cabeçalho"
gerar "$mac/Gerado/cabecalho" --headers
gerar "$mac/Gerado/cabecalho" --modulemap --module-name m3gan_ponteFFI \
    --modulemap-filename module.modulemap

# Tira a depuração e o bitcode da biblioteca padrão, que nunca entram no app. Só depois
# de gerar a ponte, que lê a biblioteca inteira.
etapa "tira a depuração da biblioteca"
libs=$(rustc --print sysroot)/lib
DYLD_LIBRARY_PATH=$libs LD_LIBRARY_PATH=$libs "$(rustc --print target-libdir)/../bin/rust-objcopy" \
    --strip-debug \
    --remove-section=__LLVM,__bitcode --remove-section=__LLVM,__cmdline \
    --remove-section=.llvmbc --remove-section=.llvmcmd \
    "$biblioteca" "$mac/Gerado/biblioteca/libm3gan_ponte.a"
etapa "pronto"
