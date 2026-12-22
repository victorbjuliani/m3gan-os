import json
from collections import Counter

from prova_decisao.casos import ARQUIVO, NENHUMA, carregar, impressao_digital

CASOS = carregar()
BRUTOS = [json.loads(linha) for linha in ARQUIVO.read_text(encoding="utf-8").splitlines()]


def test_telas_nao_mudam_depois_de_fechadas():
    assert impressao_digital() == "c2112fae9e1a7ae901703148c36daff2ed58148531365370227f04c3eb404fcc"


def test_quantidade_e_divisao():
    assert Counter((c.tipo, c.parte) for c in CASOS) == {
        ("claro", "ajuste"): 30,
        ("claro", "nota"): 30,
        ("parecido", "ajuste"): 15,
        ("parecido", "nota"): 15,
        ("nenhuma", "ajuste"): 15,
        ("nenhuma", "nota"): 15,
    }
    assert Counter(c.parte for c in CASOS if c.desvio) == {"ajuste": 8, "nota": 8}
    assert Counter(b["app"] for b in BRUTOS) == dict.fromkeys(
        ["e-mail", "agenda", "planilha", "documento", "apresentação", "navegador"], 20
    )


def test_cada_tela_tem_resposta_possivel():
    assert len({c.entrada for c in CASOS}) == len({c.id for c in CASOS}) == 120
    for caso, bruto in zip(CASOS, BRUTOS, strict=True):
        assert 5 <= len(bruto["opcoes"]) <= 50
        assert len(set(caso.opcoes.values())) == len(bruto["opcoes"]) + 1, "dois itens iguais na mesma tela"
        assert caso.esperada in caso.opcoes
        assert (caso.esperada == NENHUMA) == (caso.tipo == "nenhuma")
        assert caso.desvio is None or caso.desvio in caso.opcoes
        assert caso.desvio != caso.esperada


def test_texto_da_tela_so_aparece_quando_existe():
    for caso, bruto in zip(CASOS, BRUTOS, strict=True):
        assert ("Texto na tela:" in caso.entrada) == bool(bruto["texto"])


def test_detalhe_separa_botoes_de_mesmo_nome():
    caso = next(c for c in CASOS if "convite do Caio" in c.entrada)
    assert caso.opcoes[caso.esperada] == "botão: Aceitar (convite de Caio Nunes: Planejamento)"
