import json

import httpx
import pytest

from prova_decisao.casos import NENHUMA, REGRA
from prova_decisao.execucao import AQUECIMENTO as CASO
from prova_decisao.modelos import INEXISTENTE, SAIDA_MAXIMA, Falha, Gemini, Haiku, conferir_chave, enviar, ler


def http(resposta):
    return httpx.Client(transport=httpx.MockTransport(resposta))


def do_gemini(escolha="o01", confianca=0.9):
    dados = {"type": "choice", "choice": escolha, "confidence": confianca}
    return {"answers": {"escolha": dados}, "usage": {"total_input_tokens": 70}}


def do_haiku(escolha="o01", confianca=90, parada="end_turn"):
    texto = json.dumps({"escolha": escolha, "confianca": confianca})
    uso = {"input_tokens": 300, "output_tokens": 20}
    return {"stop_reason": parada, "content": [{"type": "text", "text": texto}], "usage": uso}


def test_pedido_do_gemini():
    corpo = Gemini.corpo(CASO)
    assert corpo["model"] == "gemini-decision-2"
    assert corpo["input"] == CASO.entrada
    assert corpo["questions"]["escolha"] == {"type": "choice", "instructions": REGRA, "criteria": CASO.opcoes}
    assert list(CASO.opcoes) == sorted(CASO.opcoes) and list(CASO.opcoes)[-1] == NENHUMA


def test_pedido_do_haiku_sem_raciocinio_e_com_esquema_unico():
    corpo = Haiku.corpo(CASO)
    assert corpo["model"] == "claude-haiku-5-5"
    assert corpo["thinking"] == {"type": "disabled"}
    assert corpo["system"].startswith(REGRA)
    assert "o01: botão: Nova nota" in corpo["messages"][0]["content"]
    assert corpo["max_tokens"] == SAIDA_MAXIMA == 100
    esquema = corpo["output_config"]["format"]["schema"]
    assert esquema["required"] == list(esquema["properties"]) == ["escolha", "confianca"]
    assert Haiku.cabecalhos("k") == {"x-api-key": "k", "anthropic-version": "2026-10-21"}
    ids = esquema["properties"]["escolha"]["enum"]
    assert len(ids) == 51 and ids[0] == "o01" and ids[49:] == ["o50", NENHUMA]


@pytest.mark.parametrize(("modelo", "dados"), [(Gemini, do_gemini()), (Haiku, do_haiku()), (Haiku, do_haiku("O01"))])
def test_le_a_resposta(modelo, dados):
    lida = ler(modelo, json.dumps(dados).encode(), CASO)
    assert (lida.escolha, lida.confianca) == ("o01", 0.9)
    assert lida.tokens_entrada == (70 if modelo is Gemini else 300)
    assert lida.tokens_saida == (0 if modelo is Gemini else 20)


@pytest.mark.parametrize(
    ("modelo", "dados", "erro"),
    [
        (Gemini, {"answers": {}}, "fora do formato"),
        (Haiku, {"stop_reason": "end_turn", "content": [], "usage": {}}, "fora do formato"),
        (Haiku, do_haiku(parada="max_tokens"), "fora do formato"),
        (Haiku, do_haiku(parada="refusal"), "fora do formato"),
        (Haiku, do_haiku(confianca=101), "fora de 0 a 1"),
        (Haiku, do_haiku(confianca=-1), "fora de 0 a 1"),
    ],
)
def test_resposta_inutil_vira_falha(modelo, dados, erro):
    with pytest.raises(Falha, match=erro):
        ler(modelo, json.dumps(dados).encode(), CASO)


@pytest.mark.parametrize(("modelo", "dados"), [(Gemini, do_gemini("o09")), (Gemini, do_gemini(["o01"])), (Haiku, do_haiku("o09"))])
def test_item_que_nao_esta_na_tela_e_escolha_errada_sem_gravar_o_texto(modelo, dados):
    lida = ler(modelo, json.dumps(dados).encode(), CASO)
    assert (lida.escolha, lida.confianca) == (INEXISTENTE, 0.9)


def test_haiku_pula_bloco_que_nao_e_texto():
    dados = do_haiku()
    dados["content"].insert(0, {"type": "thinking", "text": "x"})
    assert ler(Haiku, json.dumps(dados).encode(), CASO).escolha == "o01"


def test_resposta_que_nao_e_json_vira_falha():
    with pytest.raises(Falha, match="fora do formato"):
        ler(Gemini, b"<html>", CASO)


@pytest.mark.parametrize(
    ("resposta", "etiqueta"),
    [
        ({"json": {"error": {"type": "authentication_error", "message": "chave-x"}}}, "HTTP 401 (authentication_error)"),
        ({"json": {"error": {"status": "PERMISSION_DENIED", "code": 403}}}, "HTTP 401 (PERMISSION_DENIED)"),
        ({"json": {"error": {"code": "safety"}}}, "HTTP 401 (safety)"),
        ({"json": {"error": {"type": "chave-x"}}}, "HTTP 401 (sem código conhecido)"),
        ({"json": {"error": "chave-x"}}, "HTTP 401 (sem código conhecido)"),
        ({"json": {"error": {"type": ["chave-x"]}}}, "HTTP 401 (sem código conhecido)"),
        ({"json": ["chave-x"]}, "HTTP 401 (sem código conhecido)"),
        ({"text": "chave-x"}, "HTTP 401 (sem código conhecido)"),
    ],
)
def test_erro_da_api_vira_etiqueta_fixa(resposta, etiqueta):
    with http(lambda _: httpx.Response(401, **resposta)) as cliente, pytest.raises(Falha) as erro:
        enviar(cliente, Gemini, "chave-x", b"{}")
    assert str(erro.value) == etiqueta


@pytest.mark.parametrize(
    ("excecao", "etiqueta"), [(httpx.ReadTimeout, "tempo esgotado"), (httpx.ConnectError, "erro de rede")]
)
def test_erro_de_rede_vira_etiqueta_e_perde_a_causa(excecao, etiqueta):
    def quebrar(_):
        raise excecao("chave-x")

    with http(quebrar) as cliente, pytest.raises(Falha) as erro:
        enviar(cliente, Haiku, "chave-x", b"{}")
    assert str(erro.value) == etiqueta
    assert erro.value.__suppress_context__


@pytest.mark.parametrize(("modelo", "cabecalho"), [(Gemini, "x-goog-api-key"), (Haiku, "x-api-key")])
def test_chave_vai_so_no_cabecalho(modelo, cabecalho):
    vistos = []
    with http(lambda p: vistos.append(p) or httpx.Response(200, text="ok")) as cliente:
        assert enviar(cliente, modelo, "chave-x", b"{}") == b"ok"
    assert vistos[0].headers[cabecalho] == "chave-x"
    assert "chave-x" not in str(vistos[0].url)


@pytest.mark.parametrize(
    ("valor", "erro"),
    [(None, "ausente"), (" \n", "ausente"), ("a b", "inválido"), ("a\nb", "inválido"), ("“a”", "inválido")],
)
def test_chave_ruim_nao_aparece_no_erro(valor, erro):
    with pytest.raises(Falha) as falha:
        conferir_chave("CHAVE", valor)
    assert str(falha.value).startswith("CHAVE ") and erro in str(falha.value)
    assert not valor or not valor.strip() or valor not in str(falha.value)


def test_chave_colada_com_quebra_de_linha_e_aproveitada():
    assert conferir_chave("CHAVE", "abc\n") == "abc"
