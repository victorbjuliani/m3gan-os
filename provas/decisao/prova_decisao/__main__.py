"""python -m prova_decisao ensaio|real --saida PASTA"""

import argparse
import json
import os
import sys
import time
from datetime import UTC, datetime
from pathlib import Path

import httpx

from .casos import carregar, impressao_digital
from .ensaio import RelogioFalso, gravadas
from .execucao import AQUECIMENTO, MODELOS, TETO_HAIKU, Executor
from .modelos import Falha, conferir_chave
from .relatorio import escrever


def rodar(modo: str, pasta: Path, teto_haiku: float = TETO_HAIKU) -> int:
    casos, relogio, transporte = carregar(), time, None
    descricao = "real"
    if modo == "ensaio":
        relogio = RelogioFalso()
        transporte = gravadas(casos, relogio)
        descricao = "ensaio, com respostas inventadas. Os números não dizem nada sobre os modelos"
    try:
        chaves = {
            m.nome: conferir_chave(m.variavel, "ensaio" if transporte else os.environ.get(m.variavel)) for m in MODELOS
        }
    except Falha as falha:
        print(f"Não rodou: {falha}.")
        return 2
    pasta.mkdir(parents=True, exist_ok=True)
    registros: list[dict] = []
    with (
        httpx.Client(transport=transporte, timeout=30, limits=httpx.Limits(keepalive_expiry=60)) as http,
        (pasta / "chamadas.jsonl").open("w", encoding="utf-8") as arquivo,
    ):
        executor = Executor(http, chaves, relogio, teto_haiku)
        recusas = [f"{m.variavel}: {r['falha']}" for m in MODELOS if (r := executor.chamar(m, AQUECIMENTO, 0))["falha"]]
        if recusas:
            print("Não rodou. A primeira chamada falhou em " + "; ".join(recusas) + ".")
            return 2

        def gravar(registro: dict) -> None:
            registros.append(registro)
            arquivo.write(json.dumps(registro, ensure_ascii=False) + "\n")
            arquivo.flush()

        completa = executor.rodar(casos, gravar)
    contexto = {
        "Modo": descricao,
        "Data": f"{datetime.now(UTC):%Y-%m-%d %H:%M} UTC",
        "Versão": os.environ.get("GITHUB_SHA", "local"),
        "Telas": f"{len(casos)}, sha256 {impressao_digital()}",
    }
    texto = escrever(registros, casos, executor.contas, contexto)
    (pasta / "relatorio.md").write_text(texto, encoding="utf-8")
    print(texto)
    return 0 if completa else 3


if __name__ == "__main__":
    argumentos = argparse.ArgumentParser(prog="prova_decisao")
    argumentos.add_argument("modo", choices=["ensaio", "real"])
    argumentos.add_argument("--saida", type=Path, required=True)
    lidos = argumentos.parse_args()
    sys.exit(rodar(lidos.modo, lidos.saida))
