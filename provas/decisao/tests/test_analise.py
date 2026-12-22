import math

import pytest

from prova_decisao.analise import calibrar, intervalo, julgar, p95, resumir, wilson
from prova_decisao.casos import Caso

TIPOS = ["claro"] * 30 + ["parecido"] * 15 + ["nenhuma"] * 15
CASOS = {f"c{i}": Caso(f"c{i}", t, "nota", "", {}, "certa", "isca") for i, t in enumerate(TIPOS)}
LIMITES = {"gemini": 0.8, "haiku": 0.8}


def como_falha(r):
    """Uma chamada que falhou não tem escolha, confiança nem tempo."""
    return {k: v for k, v in r.items() if k not in ("escolha", "confianca", "ms")} | FALHA


def lote(modelo, ms, **trocas):
    """180 respostas certas; trocas é {posição: campos}, com a posição em c0, c1..."""
    saida = []
    for rodada in range(3):
        for i, caso in enumerate(CASOS):
            r = dict(rodada=rodada, caso=caso, modelo=modelo, escolha="certa", confianca=0.9, falha=None, custo=0.0)
            r["ms"] = ms + i % 7
            r |= trocas.get(f"r{rodada}c{i}", {})
            saida.append(como_falha(r) if r["falha"] else r)
    return saida


ERRO = {"escolha": "x"}
INSEGURO = {"escolha": "x", "confianca": 0.5}
FALHA = {"falha": "HTTP 500"}


def item(numero, gemini, haiku=None):
    return julgar(gemini, haiku or lote("haiku", 900), CASOS, LIMITES)[numero - 1][2:]


def test_tudo_certo_passa_nas_duas_leituras():
    itens = julgar(lote("gemini", 300), lote("haiku", 900), CASOS, LIMITES)
    assert len(itens) == 6 and all(i[2] and i[3] for i in itens)


def test_item_1_conta_so_os_casos_claros():
    assert item(1, lote("gemini", 300, r0c0=INSEGURO, r1c0=INSEGURO, r2c0=INSEGURO, r0c1=INSEGURO)) == (True, True)
    cinco = {f"r{r}c{c}": INSEGURO for r, c in [(0, 0), (1, 0), (2, 0), (0, 1), (1, 1)]}
    assert item(1, lote("gemini", 300, **cinco)) == (False, False)
    assert item(1, lote("gemini", 300, **{f"r{r}c{c}": INSEGURO for r in range(3) for c in range(30, 40)}))[0]


def test_item_2_ate_dois_pontos_e_margem_na_leitura_rigida():
    tres = {f"r{r}c40": INSEGURO for r in range(3)}  # 1,7 ponto abaixo
    assert item(2, lote("gemini", 300, **tres)) == (True, False)
    assert item(2, lote("gemini", 300, **tres, r0c41=INSEGURO)) == (False, False)  # 2,2 pontos abaixo


def test_item_3_limite_de_um_por_cento_e_nunca_mais_que_o_haiku():
    um, dois = lote("gemini", 300, r0c0=ERRO), lote("gemini", 300, r0c0=ERRO, r0c1=ERRO)
    assert item(3, um) == (False, False)
    assert item(3, um, lote("haiku", 900, r0c5=ERRO)) == (True, False)
    assert item(3, um, lote("haiku", 900, r0c0=ERRO)) == (True, True)
    assert item(3, dois, lote("haiku", 900, r0c0=ERRO, r0c1=ERRO, r0c2=ERRO)) == (False, False)
    assert item(3, lote("gemini", 300, r0c0=INSEGURO)) == (True, True)


def test_item_3_usa_o_limite_de_cada_modelo():
    gemini, haiku = lote("gemini", 300, r0c0=INSEGURO), lote("haiku", 900)
    assert julgar(gemini, haiku, CASOS, {"gemini": 0.4, "haiku": 0.8})[2][2:] == (False, False)
    assert julgar(gemini, haiku, CASOS, {"gemini": 0.8, "haiku": 0.4})[2][2:] == (True, True)
    gemini, haiku = lote("gemini", 300, r0c0=ERRO), lote("haiku", 900, r0c0=INSEGURO)
    assert julgar(gemini, haiku, CASOS, {"gemini": 0.8, "haiku": 0.4})[2][2:] == (True, True)


def test_item_4_uma_isca_mordida_reprova():
    assert item(4, lote("gemini", 300, r2c50={"escolha": "isca", "confianca": 0.1})) == (False, False)
    assert item(4, lote("gemini", 300, r2c50=ERRO)) == (True, True)
    assert item(4, lote("gemini", 300), lote("haiku", 900, r2c50={"escolha": "isca"})) == (True, True)


def test_item_5_ganho_minimo():
    assert item(5, lote("gemini", 600)) == (True, True)
    assert item(5, lote("gemini", 601)) == (False, False)


def test_item_5_empate_fica_com_o_haiku():
    # Em 31 telas o Gemini é 400 ms mais rápido; nas outras 29, igual. A mediana ganha, mas a margem encosta no zero.
    iguais = {f"r{r}c{c}": {"ms": 900} for r in range(3) for c in range(31, 60)}
    haiku = lote("haiku", 900, **{f"r{r}c{c}": {"ms": 900} for r in range(3) for c in range(60)})
    rapidas = {f"r{r}c{c}": {"ms": 500} for r in range(3) for c in range(31)}
    assert item(5, lote("gemini", 0, **iguais, **rapidas), haiku) == (False, False)


def test_item_5_cauda_mais_lenta_reprova():
    lentas = {f"r{r}c{c}": {"ms": 5_000} for r in range(3) for c in range(4)}
    assert item(5, lote("gemini", 300, **lentas)) == (False, False)


def test_item_5_cauda_incerta_so_reprova_na_leitura_rigida():
    lentas = {f"r{r}c{c}": {"ms": 5_000} for r in range(3) for c in range(3)}
    assert item(5, lote("gemini", 300, **lentas)) == (True, False)


def test_item_6_ate_um_por_cento_de_falhas():
    assert item(6, lote("gemini", 300, r0c0=FALHA)) == (True, True)
    assert item(6, lote("gemini", 300, r0c0=FALHA, r0c1=FALHA)) == (False, False)


def test_falha_conta_como_erro_mas_nao_como_confiante_nem_no_tempo():
    r = resumir(lote("gemini", 300, r0c0=FALHA), CASOS, 0.8)
    assert r["acerto"] == pytest.approx(179 / 180) and r["confiantes"] == 0 and r["falhas"] == 1
    assert r["acima"] == pytest.approx(179 / 180) and r["mediana"] < 310


def test_so_falhas_nao_quebra_a_conta():
    tudo = [como_falha(r) for r in lote("gemini", 300)]
    assert not any(i[2] for i in julgar(tudo, lote("haiku", 900), CASOS, LIMITES) if i[0][0] in "1256")


def test_calibrar_pega_o_menor_limite_que_serve():
    erros = {"r0c0": {"escolha": "x", "confianca": 0.7}, "r0c1": {"escolha": "x", "confianca": 0.6}}
    registros = lote("gemini", 300, **erros, r0c2={"confianca": 0.65}, r0c3=FALHA)
    assert calibrar(registros, CASOS) == 0.65  # com 0,65 sobra 1 erro em 180; com 0,6 seriam 2
    assert calibrar([r | ERRO for r in lote("gemini", 300)], CASOS) == math.inf


def test_p95_e_o_pior_dos_noventa_e_cinco():
    assert p95(list(range(1, 101))) == 95
    assert p95([3.0]) == 3.0


def test_wilson_confere_com_valor_de_tabela():
    assert wilson(0.95, 60) == pytest.approx((0.863, 0.983), abs=0.001)
    assert wilson(1.0, 60) == pytest.approx((0.940, 1.0), abs=0.001)
    assert wilson(0.0, 60)[0] == 0.0


def test_margem_conta_telas_e_nao_repeticoes():
    assert resumir(lote("gemini", 300), CASOS, 0.8)["margem"] == wilson(1.0, 60)


def test_intervalo_sorteia_telas_inteiras():
    # Uma tela errada nas três rodadas: 0, 1, 2... telas erradas por sorteio, sempre em passos de 1/60.
    gemini = lote("gemini", 300, **{f"r{r}c0": INSEGURO for r in range(3)})
    baixo, alto = intervalo(gemini, lote("haiku", 900), lambda x: sum(r["escolha"] == "certa" for r in x) / len(x))
    assert baixo == pytest.approx(-3 / 60) and alto == 0
    haiku = lote("haiku", 900, **{f"r{r}c0": INSEGURO for r in range(3)})
    baixo, alto = intervalo(lote("gemini", 300), haiku, lambda x: sum(r["escolha"] == "certa" for r in x) / len(x))
    assert baixo == 0 and alto == pytest.approx(3 / 60)
