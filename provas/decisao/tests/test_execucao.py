import inspect
import json

import httpx
import pytest

from prova_decisao.casos import carregar
from prova_decisao.ensaio import ARQUIVO, RelogioFalso, gravadas
from prova_decisao.__main__ import rodar as programa
from prova_decisao.execucao import AQUECIMENTO, FOLGA_ENTRADA, TETO_HAIKU, Conta, Executor, TetoAtingido
from prova_decisao.modelos import SAIDA_MAXIMA, Gemini, Haiku

CHAVES = {"gemini": "k", "haiku": "k"}
CASOS = carregar()


def rodar(casos, teto=1.0, transporte=None):
    relogio, registros, instantes = RelogioFalso(), [], []
    interno = transporte or gravadas(CASOS, relogio)

    def anotar(pedido):
        instantes.append((str(pedido.url), relogio.tempo))
        return interno.handler(pedido)

    with httpx.Client(transport=httpx.MockTransport(anotar)) as http:
        executor = Executor(http, CHAVES, relogio, teto)
        completa = executor.rodar(casos, registros.append)
    return completa, registros, instantes, executor


def test_tres_rodadas_em_ordem_alternada():
    completa, registros, _, _ = rodar(CASOS[:2])
    assert completa
    assert [(r["rodada"], r["caso"], r["modelo"][0]) for r in registros] == [
        (1, "c001", "g"), (1, "c001", "h"), (1, "c002", "h"), (1, "c002", "g"),
        (2, "c001", "h"), (2, "c001", "g"), (2, "c002", "g"), (2, "c002", "h"),
        (3, "c001", "g"), (3, "c001", "h"), (3, "c002", "h"), (3, "c002", "g"),
    ]  # fmt: skip


def test_mede_o_tempo_da_chamada_sem_a_espera():
    _, registros, _, _ = rodar(CASOS[:5])
    gravado = json.loads(ARQUIVO.read_text())
    for r in registros:
        assert r["ms"] == pytest.approx(gravado[r["modelo"]][r["caso"]]["ms"])


def test_gemini_fica_abaixo_dos_limites_do_nivel_gratuito():
    _, registros, instantes, _ = rodar(CASOS)
    tokens = [r["tokens_entrada"] for r in registros if r["modelo"] == "gemini"]
    horas = [t for url, t in instantes if url == Gemini.url]
    assert len(horas) == 360
    for i, inicio in enumerate(horas):
        janela = [t for h, t in zip(horas[i:], tokens[i:], strict=True) if h < inicio + 60]
        assert len(janela) <= 200 and sum(janela) <= 50_000


def test_relogio_falso_recusa_espera_negativa_como_o_real():
    with pytest.raises(ValueError):
        RelogioFalso().sleep(-1)


def test_ritmo_respeita_o_limite_mais_apertado():
    conta = Conta(Gemini, 1)
    conta.ocupar(10, 1)
    assert conta.livre == pytest.approx(10 + 60 / 150)
    conta.ocupar(10, 4_200)
    assert conta.livre == pytest.approx(16)


def test_falha_sem_consumo_conta_o_pior_caso_no_gasto_e_no_ritmo():
    cliente = httpx.MockTransport(lambda _: httpx.Response(500))
    _, registros, instantes, executor = rodar(CASOS[:1], transporte=cliente)
    assert {r["falha"] for r in registros} == {"HTTP 500 (sem código conhecido)"}
    corpo = json.dumps(Haiku.corpo(CASOS[0]), ensure_ascii=False).encode()
    pior = (len(corpo) + FOLGA_ENTRADA) * 0.10e-6 + SAIDA_MAXIMA * 0.50e-6
    conta = executor.contas["haiku"]
    assert conta.medido == 0 and conta.sem_medida == pytest.approx(3 * pior)
    do_gemini = json.dumps(Gemini.corpo(CASOS[0]), ensure_ascii=False).encode()
    horas = [t for url, t in instantes if url == Gemini.url]
    assert horas[1] - horas[0] >= len(do_gemini) * 60 / 42_000 - 1e-9


def test_custo_usa_o_preco_por_token():
    assert Conta(Haiku, 1).custo(1_000_000, 1_000_000) == pytest.approx(0.60)
    assert Conta(Gemini, 1).custo(1_000_000, 0) == pytest.approx(0.10)


def test_para_antes_de_passar_do_teto():
    completa, registros, instantes, executor = rodar(CASOS, teto=0.002)
    conta = executor.contas["haiku"]
    assert not completa and 0 < len(registros) < 720
    assert len(instantes) == len(registros), "nenhuma chamada sai depois do teto"
    assert conta.medido + conta.sem_medida <= 0.002
    assert conta.medido == pytest.approx(sum(r["custo"] for r in registros if r["modelo"] == "haiku"))


def test_teto_padrao_e_de_um_dolar():
    assert TETO_HAIKU == 1
    assert inspect.signature(programa).parameters["teto_haiku"].default == 1
    assert inspect.signature(Executor).parameters["teto_haiku"].default == 1


def test_teto_vale_so_para_o_haiku():
    completa, registros, _, _ = rodar(CASOS[:1], teto=0.0)
    assert not completa and [r["modelo"] for r in registros] == ["gemini"]


@pytest.mark.parametrize("campo", ["medido", "sem_medida"])
def test_teto_soma_o_medido_e_o_sem_medida(campo):
    conta = Conta(Haiku, 0.01)
    setattr(conta, campo, 0.01 - conta.pior_caso(b"x" * 100) - 1e-9)
    conta.reservar(b"x" * 100)
    with pytest.raises(TetoAtingido):
        conta.reservar(b"x" * 200)


def test_pior_caso_cobre_a_entrada_em_bytes():
    corpo = json.dumps(Haiku.corpo(AQUECIMENTO), ensure_ascii=False).encode()
    assert Conta(Haiku, 1).pior_caso(corpo) > Conta(Haiku, 1).custo(len(corpo), SAIDA_MAXIMA)
