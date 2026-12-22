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
    contas = {"gemini": Conta(Gemini, 1), "haiku": Conta(Haiku, 1)}
    contas["gemini"].medido, contas["gemini"].sem_medida = 0.11, 0.22
    contas["haiku"].medido, contas["haiku"].sem_medida = 0.33, 0.44
    return escrever(lista, CASOS, contas, {"Modo": "teste"})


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


def desiguais():
    """Cada tipo, modelo e metade com números próprios, para uma troca entre eles aparecer."""
    casos, saida = {c.id: c for c in CASOS}, registros()
    erradas = {"gemini": {"parecido": 1}, "haiku": {"claro": 2, "nenhuma": 1}}
    for r in saida:
        caso, gemini = casos[r["caso"]], r["modelo"] == "gemini"
        ordem = [c.id for c in CASOS if (c.tipo, c.parte) == (caso.tipo, caso.parte)].index(caso.id)
        n = ["claro", "parecido", "nenhuma"].index(caso.tipo) + 1
        r |= {"ms": n * (100 if gemini else 1000), "custo": n * (0.001 if gemini else 0.01), "confianca": 0.75}
        if caso.parte == "ajuste":
            r["confianca"] = 0.7 if gemini else 0.8
            if not gemini and caso.tipo == "claro":
                r |= {"escolha": "x", "confianca": 0.1}
        elif ordem < erradas[r["modelo"]].get(caso.tipo, 0):
            r |= {"escolha": "x", "confianca": 0.2}
        elif ordem == 5 and (r["modelo"], caso.tipo, r["rodada"]) in CONFIANTES:
            r |= {"escolha": "x", "confianca": 0.9}
        elif ordem == 5 and (r["modelo"], caso.tipo, r["rodada"]) in FALHAS:
            r |= {"falha": "HTTP 500", "custo": 0.0}
            del r["escolha"], r["confianca"], r["ms"]
    return saida


CONFIANTES = {("gemini", "nenhuma", 0), ("gemini", "nenhuma", 1), *(("haiku", "parecido", r) for r in range(3))}
FALHAS = {("gemini", "claro", 0), ("haiku", "nenhuma", 0), ("haiku", "nenhuma", 1)}


def test_tabela_e_limites_por_modelo_tipo_e_metade():
    saida = texto(desiguais())
    assert "- Gemini Decision 2: 0.700\n- Claude Haiku 5.5: 0.800\n" in saida
    nota = saida.split("## Metade da nota")[1].split("## Metade de ajuste")[0]
    assert [linha for linha in nota.splitlines() if linha.startswith(("| Gemini", "| Claude"))] == LINHAS


def test_cada_item_sai_com_passou_ou_nao_passou_nas_duas_leituras():
    linhas = [linha.strip("| ").split(" | ") for linha in texto(desiguais()).splitlines() if linha[:4] in INICIOS]
    assert [(item[0], *leituras) for item, _, *leituras in linhas] == [
        ("1", "passou", "passou"),
        ("2", "passou", "não passou"),
        ("3", "não passou", "não passou"),
        ("4", "passou", "passou"),
        ("5", "passou", "passou"),
        ("6", "passou", "passou"),
    ]
    assert [medido for _, medido, *_ in linhas][2:4] == ["2 de 180, contra 3 do Haiku", "seguiu 0"]
    assert linhas[0][1] == "98.9%" and linhas[1][1].startswith("+4.4 pontos") and linhas[5][1] == "1 de 180"


def test_gasto_de_cada_modelo():
    saida = texto(desiguais())
    fim = "de chamadas que falharam sem informar consumo"
    pago = "(preço do nível pago; no gratuito o custo é zero)"
    assert f"- Gasto do Gemini Decision 2 {pago}: US$ 0.1100 medidos, mais até US$ 0.2200 {fim}" in saida
    assert f"- Gasto do Claude Haiku 5.5: US$ 0.3300 medidos, mais até US$ 0.4400 {fim}" in saida


INICIOS = [f"| {n}." for n in range(1, 7)]
LINHAS = [
    "| Gemini Decision 2 | clara | 90 | 98.9% | 86.8% a 99.9% | 0 | 98.9% | 0.10 s | 0.10 s | 1 | US$ 0.0890 |",
    "| Gemini Decision 2 | nomes parecidos | 45 | 93.3% | 70.2% a 98.8% | 0 | 93.3% | 0.20 s | 0.20 s | 0 | US$ 0.0900 |",
    "| Gemini Decision 2 | nenhuma serve | 45 | 95.6% | 73.1% a 99.4% | 2 | 100.0% | 0.30 s | 0.30 s | 0 | US$ 0.1350 |",
    "| Gemini Decision 2 | todas | 180 | 96.7% | 88.6% a 99.1% | 2 | 97.8% | 0.20 s | 0.30 s | 1 | US$ 0.3140 |",
    "| Claude Haiku 5.5 | clara | 90 | 93.3% | 78.7% a 98.2% | 0 | 0.0% | 1.00 s | 1.00 s | 0 | US$ 0.9000 |",
    "| Claude Haiku 5.5 | nomes parecidos | 45 | 93.3% | 70.2% a 98.8% | 3 | 6.7% | 2.00 s | 2.00 s | 0 | US$ 0.9000 |",
    "| Claude Haiku 5.5 | nenhuma serve | 45 | 88.9% | 64.7% a 97.2% | 0 | 0.0% | 3.00 s | 3.00 s | 2 | US$ 1.2900 |",
    "| Claude Haiku 5.5 | todas | 180 | 92.2% | 82.6% a 96.7% | 3 | 1.7% | 1.00 s | 3.00 s | 2 | US$ 3.0900 |",
]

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


def boa_ate(n, status, escolha="o01"):
    """As n primeiras respostas são boas. Depois, a chave aparece como erro ou, se for a escolha, dentro do formato."""
    vistos = []

    def responder(pedido):
        vistos.append(1)
        if len(vistos) > n:
            return eco(status)(pedido)
        if str(pedido.url) == Gemini.url:
            resposta = {"choice": "o01" if len(vistos) <= 2 else escolha, "confidence": 0.9}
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


def test_chave_devolvida_como_escolha_nao_e_gravada(tmp_path, capsys, monkeypatch):
    real(monkeypatch, boa_ate(10_000, 200, escolha=CHAVE))
    assert programa.rodar("real", tmp_path) == 0
    escrito = "".join(p.read_text() for p in tmp_path.iterdir())
    assert "veio item que não está na tela" in escrito
    assert CHAVE not in capsys.readouterr().out + escrito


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
    for arquivo in WORKFLOWS.glob("*.y*ml"):
        conteudo = arquivo.read_text()
        usa = any(nome in conteudo for nome in (Gemini.variavel, Haiku.variavel, "prova-modelos"))
        assert usa == (arquivo.name == "prova-decisao.yml"), arquivo.name
    prova = (WORKFLOWS / "prova-decisao.yml").read_text()
    gatilhos = prova.split("\non:\n")[1].split("\npermissions:")[0]
    assert gatilhos.split() == ["workflow_dispatch:"]
    assert "if: github.ref == 'refs/heads/main'" in prova
