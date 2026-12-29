"""Confere se o custo da máscara de segredos cresce junto com a tela, e não mais depressa.

Conta no Valgrind as instruções de uma prévia, em `mascara.rs`, com a tela grande e com a pequena.
Uma medida de tempo muda com a máquina ocupada, e esta conta quase não muda.

Uso, no Linux e dentro de `nucleo/`: python3 crates/ponte/tests/custo_da_mascara.py
"""

import json
import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

# Até quantas vezes a tela grande pode custar mais. Nos de teto 6, ela é quatro vezes maior e custa
# de 3,8 a 5,4 vezes mais. Com a máscara lenta de propósito, no grau mais leve, custa 6,9.
# No último, a grande não cabe no que se procura e tem de custar menos: 0,7, e 1,4 com a lentidão.
TETOS = {
    "um campo enorme": 6,
    "muitos campos": 6,
    "Código do produto ": 6,
    "Chave ": 6,
    "Token ": 6,
    "um texto acima do teto": 6,
    "um campo acima do teto": 1,
}
CADA_CONTA = 180  # segundos. Hoje cada uma leva de 20 a 40, conforme a máquina.


def compilar():
    comando = ["cargo", "test", "--locked", "--no-run", "--message-format=json"]
    saida = subprocess.run(comando, stdout=subprocess.PIPE, text=True, check=True).stdout
    for linha in saida.splitlines():
        peca = json.loads(linha)
        if peca.get("executable") and peca["target"]["src_path"].endswith("ponte/tests/mascara.rs"):
            return peca["executable"]
    sys.exit("Não achei o teste da máscara compilado.")


def contar(programa, caso, vezes):
    comando = ["valgrind", "--tool=cachegrind", "--cache-sim=no", "--cachegrind-out-file=/dev/null"]
    comando += [programa, "--ignored", "--exact", "uma_previa_medida"]
    ambiente = os.environ | {"CASO": caso, "VEZES": str(vezes)}
    try:
        fim = subprocess.run(comando, env=ambiente, capture_output=True, text=True, timeout=CADA_CONTA)
    except subprocess.TimeoutExpired:
        print(f"{caso.strip()}, {vezes}: não terminou em {CADA_CONTA} s", flush=True)
        return None
    conta = re.search(r"I\s+refs:\s+([\d,]+)", fim.stderr)
    if fim.returncode or not conta or "1 passed" not in fim.stdout:
        sys.exit(f"A conta de {caso!r} falhou:\n{fim.stdout}{fim.stderr}")
    print(f"{caso.strip()}, {vezes}: {conta[1]} instruções", flush=True)
    return int(conta[1].replace(",", ""))


def main():
    programa = compilar()
    contas = [("nada", 1)] + [(caso, vezes) for caso in TETOS for vezes in (4, 1)]
    with ThreadPoolExecutor(os.cpu_count()) as juntas:
        custo = dict(zip(contas, juntas.map(lambda conta: contar(programa, *conta), contas)))
    passou = True
    for caso, teto in TETOS.items():
        # "nada" é o que qualquer prévia custa, e sai das duas contas.
        partes = custo["nada", 1], custo[caso, 4], custo[caso, 1]
        if None in partes or min(partes[1:]) <= partes[0]:
            razao = float("inf")
        else:
            razao = (partes[1] - partes[0]) / (partes[2] - partes[0])
        coube = razao < teto
        passou &= coube
        print(f"{caso.strip()}: {razao:.2f} vezes, com teto de {teto}{'' if coube else '. PASSOU DO TETO'}")
    sys.exit(not passou)


if __name__ == "__main__":
    main()
