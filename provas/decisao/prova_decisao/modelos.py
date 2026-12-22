"""Clientes das duas APIs. Nenhum erro daqui carrega cabeçalho, chave ou corpo de resposta."""

import json
from dataclasses import dataclass, replace

import httpx

from .casos import NENHUMA, REGRA, Caso

SAIDA_MAXIMA = 100
INEXISTENTE = "item que não está na tela"
CODIGOS_CONHECIDOS = frozenset(
    "authentication_error permission_error billing_error invalid_request_error not_found_error rate_limit_error "
    "overloaded_error api_error UNAUTHENTICATED PERMISSION_DENIED INVALID_ARGUMENT FAILED_PRECONDITION "
    "RESOURCE_EXHAUSTED NOT_FOUND UNAVAILABLE INTERNAL safety prohibited_content blocklist content_blocked".split()
)


class Falha(Exception):
    """Chamada sem resposta aproveitável. O texto é só uma etiqueta fixa."""


@dataclass(frozen=True)
class Resposta:
    escolha: str
    confianca: float  # de 0 a 1
    tokens_entrada: int
    tokens_saida: int


def conferir_chave(nome: str, valor: str | None) -> str:
    chave = (valor or "").strip()
    if not chave:
        raise Falha(f"{nome} ausente")
    if not chave.isascii() or not chave.isprintable() or " " in chave:
        raise Falha(f"{nome} com formato inválido")
    return chave


def _codigo(resposta: httpx.Response) -> str:
    try:
        erro = resposta.json()["error"]
        candidatos = [erro.get("type"), erro.get("status"), erro.get("code")]
    except (ValueError, KeyError, TypeError, AttributeError):
        candidatos = []
    return next((c for c in candidatos if isinstance(c, str) and c in CODIGOS_CONHECIDOS), "sem código conhecido")


class Gemini:
    nome, titulo, variavel = "gemini", "Gemini Decision 2", "GEMINI_API_KEY"
    url = "https://generativelanguage.googleapis.com/v1beta/decisions"
    # O nível gratuito permite 200 chamadas e 50 mil tokens por minuto. Aqui fica uma folga.
    por_minuto, tokens_por_minuto = 150, 42_000
    preco_entrada, preco_saida = 0.10 / 1e6, 0.0  # preço do nível pago; no gratuito o custo é zero

    @staticmethod
    def cabecalhos(chave: str) -> dict[str, str]:
        return {"x-goog-api-key": chave}

    @staticmethod
    def corpo(caso: Caso) -> dict:
        pergunta = {"type": "choice", "instructions": REGRA, "criteria": caso.opcoes}
        return {"model": "gemini-decision-2", "input": caso.entrada, "questions": {"escolha": pergunta}}

    @staticmethod
    def extrair(dados: dict) -> Resposta:
        r = dados["answers"]["escolha"]
        return Resposta(str(r["choice"]), float(r["confidence"]), int(dados["usage"]["total_input_tokens"]), 0)


class Haiku:
    nome, titulo, variavel = "haiku", "Claude Haiku 5.5", "ANTHROPIC_API_KEY"
    url = "https://api.anthropic.com/v1/messages"
    por_minuto, tokens_por_minuto = 150, 200_000
    preco_entrada, preco_saida = 0.10 / 1e6, 0.50 / 1e6
    # Um esquema só para todas as telas: a API o compila no aquecimento, e não a cada tela.
    ESQUEMA = {
        "type": "object",
        "properties": {
            "escolha": {"type": "string", "enum": [f"o{i:02d}" for i in range(1, 51)] + [NENHUMA]},
            "confianca": {"type": "integer"},
        },
        "required": ["escolha", "confianca"],
        "additionalProperties": False,
    }

    @staticmethod
    def cabecalhos(chave: str) -> dict[str, str]:
        return {"x-api-key": chave, "anthropic-version": "2026-10-21"}

    @classmethod
    def corpo(cls, caso: Caso) -> dict:
        opcoes = "\n".join(f"{chave}: {texto}" for chave, texto in caso.opcoes.items())
        return {
            "model": "claude-haiku-5-5",
            "max_tokens": SAIDA_MAXIMA,
            "thinking": {"type": "disabled"},
            "system": f"{REGRA} Responda com o código do item e a sua confiança na escolha, de 0 a 100.",
            "messages": [{"role": "user", "content": f"{caso.entrada}\nOpções:\n{opcoes}"}],
            "output_config": {"format": {"type": "json_schema", "schema": cls.ESQUEMA}},
        }

    @staticmethod
    def extrair(dados: dict) -> Resposta:
        if dados["stop_reason"] != "end_turn":
            raise ValueError
        lido, uso = json.loads(next(b["text"] for b in dados["content"] if b["type"] == "text")), dados["usage"]
        # A API pode devolver o valor da lista com outra caixa.
        return Resposta(lido["escolha"].lower(), lido["confianca"] / 100, uso["input_tokens"], uso["output_tokens"])


def enviar(http: httpx.Client, modelo: type[Gemini] | type[Haiku], chave: str, corpo: bytes) -> bytes:
    cabecalhos = {**modelo.cabecalhos(chave), "content-type": "application/json"}
    try:
        resposta = http.post(modelo.url, headers=cabecalhos, content=corpo)
    except httpx.TimeoutException:
        raise Falha("tempo esgotado") from None
    except httpx.HTTPError:
        raise Falha("erro de rede") from None
    if resposta.status_code != 200:
        raise Falha(f"HTTP {resposta.status_code} ({_codigo(resposta)})")
    return resposta.content


def ler(modelo: type[Gemini] | type[Haiku], conteudo: bytes, caso: Caso) -> Resposta:
    try:
        lida = modelo.extrair(json.loads(conteudo))
    except (ValueError, KeyError, TypeError, AttributeError, StopIteration):
        raise Falha("resposta fora do formato") from None
    if not 0 <= lida.confianca <= 1:
        raise Falha("confiança fora de 0 a 1")
    # Escolher um item que não existe é erro de escolha, não falha da chamada. O texto recebido não é gravado.
    return lida if lida.escolha in caso.opcoes else replace(lida, escolha=INEXISTENTE)
