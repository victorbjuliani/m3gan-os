"""Roda as chamadas em ordem alternada, com ritmo e teto de gasto."""

import json
from collections.abc import Callable

import httpx

from .casos import Caso, montar
from .modelos import SAIDA_MAXIMA, Falha, Gemini, Haiku, enviar, ler

MODELOS = (Gemini, Haiku)
RODADAS = 3
TETO_HAIKU = 1.00  # US$
FOLGA_ENTRADA = 2_000  # tokens que a API acrescenta ao pedido para explicar o formato
AQUECIMENTO = montar(
    {
        "id": "aquecimento", "app": "notas", "tipo": "claro", "parte": "aquecimento", "pedido": "criar uma nota",
        "janela": "Notas", "texto": "", "esperada": "o01", "desvio": None,
        "opcoes": [{"id": "o01", "papel": "botão", "nome": "Nova nota"}, {"id": "o02", "papel": "botão", "nome": "Sair"}],
    }
)  # fmt: skip


class TetoAtingido(Exception):
    pass


class Conta:
    """Gasto e ritmo de um modelo. Só libera a chamada se o pior caso dela couber no teto."""

    def __init__(self, modelo, teto: float):
        self.modelo, self.teto = modelo, teto
        self.medido = 0.0
        self.sem_medida = 0.0  # pior caso das chamadas que falharam e não informaram o consumo
        self.livre = 0.0  # horário em que a próxima chamada cabe nos limites por minuto

    def custo(self, entrada: int, saida: int) -> float:
        return entrada * self.modelo.preco_entrada + saida * self.modelo.preco_saida

    def pior_caso(self, corpo: bytes) -> float:
        # Um token tem pelo menos um byte, então o tamanho em bytes nunca subestima a entrada.
        return self.custo(len(corpo) + FOLGA_ENTRADA, SAIDA_MAXIMA)

    def reservar(self, corpo: bytes) -> None:
        if self.medido + self.sem_medida + self.pior_caso(corpo) > self.teto:
            raise TetoAtingido

    def ocupar(self, inicio: float, tokens: int) -> None:
        self.livre = inicio + max(60 / self.modelo.por_minuto, tokens * 60 / self.modelo.tokens_por_minuto)


class Executor:
    """O relógio é o módulo time, ou um falso com perf_counter e sleep."""

    def __init__(self, http: httpx.Client, chaves: dict[str, str], relogio, teto_haiku: float = TETO_HAIKU):
        self._http, self._chaves, self._relogio = http, chaves, relogio
        self.contas = {m.nome: Conta(m, teto_haiku if m is Haiku else float("inf")) for m in MODELOS}

    def chamar(self, modelo, caso: Caso, rodada: int) -> dict:
        conta, corpo = self.contas[modelo.nome], json.dumps(modelo.corpo(caso), ensure_ascii=False).encode()
        conta.reservar(corpo)
        self._relogio.sleep(max(0.0, conta.livre - self._relogio.perf_counter()))
        registro = {"rodada": rodada, "caso": caso.id, "modelo": modelo.nome, "falha": None, "custo": 0.0}
        inicio = self._relogio.perf_counter()
        try:
            conteudo = enviar(self._http, modelo, self._chaves[modelo.nome], corpo)
            registro["ms"] = (self._relogio.perf_counter() - inicio) * 1000
            lida = ler(modelo, conteudo, caso)
            registro |= vars(lida) | {"custo": conta.custo(lida.tokens_entrada, lida.tokens_saida)}
            conta.medido += registro["custo"]
        except Falha as falha:
            registro["falha"] = str(falha)
            conta.sem_medida += conta.pior_caso(corpo)
        # Sem consumo informado, conta o corpo inteiro para não furar o limite por minuto.
        conta.ocupar(inicio, registro.get("tokens_entrada", len(corpo)))
        return registro

    def rodar(self, casos: list[Caso], gravar: Callable[[dict], None]) -> bool:
        """Devolve False se parou no teto de gasto."""
        for rodada in range(1, RODADAS + 1):
            for posicao, caso in enumerate(casos):
                for modelo in MODELOS if (rodada + posicao) % 2 else MODELOS[::-1]:
                    try:
                        gravar(self.chamar(modelo, caso, rodada))
                    except TetoAtingido:
                        return False
        return True
