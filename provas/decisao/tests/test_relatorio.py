import json
from pathlib import Path

import httpx
import pytest

import prova_decisao.__main__ as programa
from prova_decisao.casos import carregar
from prova_decisao.execucao import Conta
from prova_decisao.modelos import Gemini, Haiku
from prova_decisao.relatorio import escrever

CASOS = carregar()
CHAVE = "chave-falsa-1234567890"
WORKFLOWS = Path(__file__).parents[3] / ".github/workflows"


def registros(ms_gemini=300, **do_gemini):
    return [
        dict(rodada=r, caso=c.id, modelo=m, escolha=c.esperada, confianca=0.9, falha=None, custo=0.001, ms=ms)
        | (do_gemini.get(c.id, {}) if m == "gemini" else {})
        for r in range(3)
        for c in CASOS
        for m, ms in (("gemini", ms_gemini), ("haiku", 900))
    ]


def texto(lista):
    return escrever(lista, CASOS, {"gemini": Conta(Gemini, 1), "haiku": Conta(Haiku, 1)}, {"Modo": "teste"})


def test_recomenda_ou_nao():
    assert "é recomendado" in texto(registros()) and "divergem" not in texto(registros())
    lento = texto(registros(ms_gemini=700))
    assert "Fica o Haiku" in lento and "é recomendado" not in lento


def test_avisa_quando_as_leituras_divergem():
    nota = next(c for c in CASOS if c.parte == "nota" and c.tipo == "parecido" and not c.desvio)
    saida = texto(registros(**{nota.id: {"escolha": "outra", "confianca": 0.1}}))
    assert saida.index("divergem") < saida.index("é recomendado")
    assert f"{nota.id}: esperada {nota.esperada}, veio outra (3x)" in saida
    assert saida.count("- Erros do Claude Haiku 5.5: nenhum\n") == 2


def test_nota_ignora_a_metade_de_ajuste():
    ajuste = {c.id: {"escolha": "x", "confianca": 0.1} for c in CASOS if c.parte == "ajuste"}
    assert "é recomendado" in texto(registros(**ajuste))


def test_execucao_incompleta_sai_sem_conclusao():
    saida = texto(registros()[:-1])
    assert "Sem conclusão" in saida and "recomendado" not in saida and "Fica o Haiku" not in saida


def test_ensaio_roda_inteiro_sem_chave(tmp_path, capsys, monkeypatch):
    for modelo in (Gemini, Haiku):
        monkeypatch.delenv(modelo.variavel, raising=False)
    assert programa.rodar("ensaio", tmp_path) == 0
    assert len((tmp_path / "chamadas.jsonl").read_text().splitlines()) == 720
    relatorio = (tmp_path / "relatorio.md").read_text()
    assert "respostas inventadas" in relatorio and "## Metade da nota" in relatorio
    assert "c010: esperada o05, veio HTTP 529 (api_error) (3x)" in relatorio
    assert relatorio in capsys.readouterr().out


def test_teto_no_programa_sai_com_erro_e_sem_conclusao(tmp_path):
    assert programa.rodar("ensaio", tmp_path, teto_haiku=0.002) == 3
    assert "Sem conclusão" in (tmp_path / "relatorio.md").read_text()


def real(monkeypatch, responder):
    for modelo in (Gemini, Haiku):
        monkeypatch.setenv(modelo.variavel, CHAVE)
    monkeypatch.setattr(programa, "time", programa.RelogioFalso())
    original = httpx.Client
    monkeypatch.setattr(
        programa.httpx, "Client", lambda **k: original(**k | {"transport": httpx.MockTransport(responder)})
    )


def eco(status):
    """Devolve a chave em todo lugar onde uma API poderia repeti-la."""

    def responder(pedido):
        assert CHAVE in str(pedido.headers.raw)
        return httpx.Response(status, json={"error": {"type": CHAVE, "message": CHAVE}, "stop_reason": CHAVE})

    return responder


def boa_ate(n, status):
    vistos = []

    def responder(pedido):
        vistos.append(1)
        if len(vistos) > n:
            return eco(status)(pedido)
        if str(pedido.url) == Gemini.url:
            resposta = {"choice": "o01", "confidence": 0.9}
            return httpx.Response(200, json={"answers": {"escolha": resposta}, "usage": {"total_input_tokens": 50}})
        conteudo = [{"type": "text", "text": json.dumps({"escolha": "o01", "confianca": 90})}]
        uso = {"input_tokens": 50, "output_tokens": 20}
        return httpx.Response(200, json={"stop_reason": "end_turn", "content": conteudo, "usage": uso})

    return responder


@pytest.mark.parametrize(("status", "codigo"), [(401, 0), (200, 0), (401, 2), (200, 2)])
def test_chave_falsa_nao_aparece_em_lugar_nenhum(tmp_path, capsys, monkeypatch, status, codigo):
    real(monkeypatch, boa_ate(codigo, status))
    assert programa.rodar("real", tmp_path) == (0 if codigo else 2)
    saida = capsys.readouterr()
    escrito = "".join(p.read_text() for p in tmp_path.iterdir())
    assert CHAVE not in saida.out + saida.err + escrito
    if codigo:
        assert "- Modo: real" in escrito
        assert ("HTTP 401 (sem código conhecido)" if status == 401 else "resposta fora do formato") in escrito


def test_primeira_chamada_recusada_diz_qual_chave(tmp_path, capsys, monkeypatch):
    real(monkeypatch, lambda p: boa_ate(9, 0)(p) if str(p.url) == Gemini.url else eco(401)(p))
    assert programa.rodar("real", tmp_path) == 2
    saida = capsys.readouterr().out
    assert "ANTHROPIC_API_KEY: HTTP 401" in saida and "GEMINI" not in saida


def test_sem_chave_nao_roda(tmp_path, capsys, monkeypatch):
    monkeypatch.setenv("GEMINI_API_KEY", CHAVE)
    monkeypatch.delenv("ANTHROPIC_API_KEY", raising=False)
    assert programa.rodar("real", tmp_path) == 2
    assert capsys.readouterr().out == "Não rodou: ANTHROPIC_API_KEY ausente.\n"


def test_so_o_workflow_manual_na_main_usa_as_chaves():
    for arquivo in WORKFLOWS.glob("*.yml"):
        conteudo = arquivo.read_text()
        usa = "secrets." in conteudo or "prova-modelos" in conteudo
        assert usa == (arquivo.name == "prova-decisao.yml"), arquivo.name
    prova = (WORKFLOWS / "prova-decisao.yml").read_text()
    gatilhos = prova.split("\non:\n")[1].split("\npermissions:")[0]
    assert gatilhos.split() == ["workflow_dispatch:"]
    assert "if: github.ref == 'refs/heads/main'" in prova
