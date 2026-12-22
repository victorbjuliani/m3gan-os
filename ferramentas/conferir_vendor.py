"""Confere se vendor/freefall/ é idêntico à lista tirada do commit de origem.

A lista é a saída de `git ls-tree -r`: modo, tipo, hash do Git e caminho.
"""

import hashlib
import os
import sys
from pathlib import Path

VENDOR = Path(__file__).resolve().parent.parent / "vendor"


def ler_lista(arquivo):
    registro = {}
    for linha in arquivo.read_text(encoding="utf-8").splitlines():
        dados, caminho = linha.split("\t", 1)
        modo, _, blob = dados.split(" ")
        registro[caminho] = (modo, blob)
    return registro


def ler_arquivo(caminho):
    if caminho.is_symlink():
        return ("link", None)
    dados = caminho.read_bytes()
    modo = "100755" if caminho.stat().st_mode & 0o100 else "100644"
    return (modo, hashlib.sha1(b"blob %d\0" % len(dados) + dados).hexdigest())


def ler_copia(pasta):
    copia = {}
    for raiz, pastas, arquivos in os.walk(pasta):
        # O os.walk põe entre as pastas o link que aponta para uma pasta.
        links = [nome for nome in pastas if Path(raiz, nome).is_symlink()]
        for nome in arquivos + links:
            caminho = Path(raiz, nome)
            copia[caminho.relative_to(pasta).as_posix()] = ler_arquivo(caminho)
    return copia


def main():
    esperado = ler_lista(VENDOR / "freefall.lista")
    copia = ler_copia(VENDOR / "freefall")
    erros = [] if esperado else ["lista vazia"]
    erros += [f"sumiu: {c}" for c in sorted(esperado.keys() - copia.keys())]
    erros += [f"sem registro: {c}" for c in sorted(copia.keys() - esperado.keys())]
    erros += [f"mudou: {c}" for c in sorted(esperado.keys() & copia.keys()) if esperado[c] != copia[c]]
    for erro in erros:
        print(erro)
    if erros:
        return 1
    print(f"vendor/freefall confere com a origem: {len(copia)} arquivos.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
