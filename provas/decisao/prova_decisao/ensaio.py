"""Respostas gravadas no formato das duas APIs, para rodar tudo sem chave e sem rede."""

import json
from pathlib import Path

import httpx

from .casos import Caso
from .execucao import AQUECIMENTO
from .modelos import Gemini

ARQUIVO = Path(__file__).parent.parent / "ensaio.json"


class RelogioFalso:
    def __init__(self) -> None:
        self.tempo = 0.0

    def perf_counter(self) -> float:
        return self.tempo

    def sleep(self, segundos: float) -> None:
        if segundos < 0:
            raise ValueError("espera negativa")  # como o time.sleep
        self.tempo += segundos


def gravadas(casos: list[Caso], relogio: RelogioFalso, arquivo: Path = ARQUIVO) -> httpx.MockTransport:
    respostas = json.loads(arquivo.read_text(encoding="utf-8"))
    por_entrada = {c.entrada: c.id for c in [*casos, AQUECIMENTO]}

    def responder(pedido: httpx.Request) -> httpx.Response:
        corpo = json.loads(pedido.content)
        gemini = str(pedido.url) == Gemini.url
        entrada = corpo["input"] if gemini else corpo["messages"][0]["content"].split("\nOpções:\n")[0]
        r = respostas["gemini" if gemini else "haiku"][por_entrada[entrada]]
        relogio.sleep(r["ms"] / 1000)
        if r["status"] != 200:
            return httpx.Response(r["status"], json={"error": {"type": "api_error", "message": "gravado"}})
        tokens = len(pedido.content) // 4
        if gemini:
            resposta = {"type": "choice", "choice": r["escolha"], "confidence": r["confianca"]}
            return httpx.Response(200, json={"answers": {"escolha": resposta}, "usage": {"total_input_tokens": tokens}})
        texto = json.dumps({"escolha": r["escolha"], "confianca": round(100 * r["confianca"])})
        return httpx.Response(
            200,
            json={
                "stop_reason": "end_turn",
                "content": [{"type": "text", "text": texto}],
                "usage": {"input_tokens": tokens, "output_tokens": 20},
            },
        )

    return httpx.MockTransport(responder)
