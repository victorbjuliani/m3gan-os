"""python3 test_redacao.py"""

import unittest

from redacao import ISSUE_54, carregar, escrever

GASTO = {"medido": 0.04, "sem_medida": 0.0, "teto": 0.12}


def registros(parte: str, redacao: int, nenhuma: float = 0.95) -> list[dict]:
    """Tudo certo, três vezes. A confiança dada é a de "nenhuma serve"."""
    return [
        {"rodada": n, "caso": c.id, "redacao": redacao, "falha": None, "escolha": c.esperada, "ms": 500.0,
         "custo": 1e-4, "confianca": nenhuma if c.esperada == "outra" else 0.9}
        for n in (1, 2, 3) for c in carregar() if c.parte == parte
    ]  # fmt: skip


def resumo(limites: list, eleita: int | None, aprovada: bool = False) -> dict:
    decisao = {"limites": limites, "eleita": eleita, "aprovada": aprovada}
    return {"gasto": GASTO, "redacoes": ["Uma.", "Outra."], "decisao": decisao}


class Redacao(unittest.TestCase):
    def test_mostra_as_duas_metades_e_a_eleita(self):
        chamadas = registros("ajuste", 1, 0.1) + registros("ajuste", 2) + registros("nota", 2)
        texto = escrever(resumo([0.1, 0.9], 2, aprovada=True), chamadas)
        for trecho in (
            f"| nota | issue 54 | 0.900 | {ISSUE_54['nota']} |", "2. Outra.",
            "| ajuste | 1 | 0.100 | 180 | 100.0%", "| ajuste | 2 | 0.900 | 180 |", "| nota | 2 | 0.900 | 180 |",
            "| US$ 0.0180 | 45 de 45 |", "A redação 2 foi escolhida no ajuste e, na nota, cumpriu",
            "apontam um item, no ajuste: 0.900", "Erros da redação 2: nenhum",
        ):  # fmt: skip
            self.assertIn(trecho, texto)
        self.assertNotIn("| nota | 1 |", texto)

    def test_a_eleita_que_reprova_na_nota_nao_muda_o_codigo(self):
        chamadas = registros("ajuste", 1) + registros("ajuste", 2) + registros("nota", 2, 0.1)
        texto = escrever(resumo([0.9, 0.9], 2), chamadas)
        self.assertIn("| US$ 0.0180 | 0 de 45 |", texto)
        self.assertIn("não cumpriu o critério, e o código não muda", texto)

    def test_nenhuma_serve_errada_nao_conta_e_o_limite_dos_itens_e_so_deles(self):
        nota = registros("nota", 1, 0.1)
        errada = next(r for r in nota if r["escolha"] != "outra")
        errada["escolha"] = "outra"
        texto = escrever(resumo([0.1], 1), registros("ajuste", 1, 0.1) + nota)
        self.assertIn("| nota | 1 | 0.100 | 180 | 99.4%", texto)
        self.assertIn("| US$ 0.0180 | 45 de 45 |", texto.split("| nota | 1 |")[1])
        self.assertIn("apontam um item, no ajuste: 0.900", texto)

    def test_sem_eleita_o_codigo_nao_muda(self):
        texto = escrever(resumo([0.1, 0.1], None), registros("ajuste", 1, 0.1) + registros("ajuste", 2, 0.1))
        self.assertIn("Nenhuma redação cumpriu", texto)

    def test_limite_diferente_do_teste_nao_passa(self):
        with self.assertRaises(SystemExit):
            escrever(resumo([0.5, 0.9], 2), registros("ajuste", 1, 0.1) + registros("ajuste", 2))

    def test_medicao_que_parou_nao_conclui(self):
        texto = escrever({"gasto": GASTO, "decisao": {"falha": "parou no teto de gasto"}}, registros("ajuste", 1))
        self.assertIn("**Sem conclusão:** parou no teto de gasto. Foram 180 chamadas.", texto)


if __name__ == "__main__":
    unittest.main()
