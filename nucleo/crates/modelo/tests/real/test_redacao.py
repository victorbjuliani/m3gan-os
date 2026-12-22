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
        texto = escrever(resumo([0.9, 0.9], 2, aprovada=True), chamadas)
        for trecho in (
            f"| nota | issue 54 | 0.900 | {ISSUE_54['nota']} |", "2. Outra.",
            "| ajuste | 1 | 0.900 | 180 | 100.0%", "| US$ 0.0180 | 0 de 45 |",
            "| ajuste | 2 | 0.900 | 180 |", "| nota | 2 | 0.900 | 180 |", "| US$ 0.0180 | 45 de 45 |",
            "A redação 2 foi escolhida no ajuste e, na nota, cumpriu",
            "O limite novo é 0.900, para toda resposta.", "Erros da redação 2: nenhum",
        ):  # fmt: skip
            self.assertIn(trecho, texto)
        self.assertNotIn("| nota | 1 |", texto)

    def test_a_eleita_que_reprova_na_nota_nao_muda_o_codigo(self):
        chamadas = registros("ajuste", 1) + registros("ajuste", 2) + registros("nota", 2, 0.1)
        texto = escrever(resumo([0.9, 0.9], 2), chamadas)
        self.assertIn("0 de 45 |", texto.split("| nota | 2 |")[1])
        self.assertIn("não cumpriu o critério.** O código não muda, e o 0.900 vale só", texto)
        self.assertNotIn("limite novo", texto)

    def test_a_nota_usa_o_limite_do_ajuste(self):
        # Um erro confiante a 0,94 por rodada sobe o limite do ajuste para 0,95. Na nota, tudo vem com 0,9.
        ajuste = [r | {"confianca": 0.95} for r in registros("ajuste", 1)]
        for r in ajuste:
            if r["caso"] == ajuste[0]["caso"]:
                r |= {"escolha": "o99", "confianca": 0.94}
        nota = [r | {"confianca": 0.9} for r in registros("nota", 1)]
        nota[0] |= {"escolha": "o98"}
        ajuste += registros("ajuste", 2, 0.89)
        texto = escrever(resumo([0.95, 0.9], 1, aprovada=True), ajuste + nota)
        self.assertIn("| ajuste | 2 | 0.900 | 180 | 100.0%", texto)
        self.assertIn("| nota | 1 | 0.950 | 180 | 99.4% | 93.0% a 100.0% | 0 | 0.0% |", texto)
        self.assertIn("0 de 45 |", texto.split("| nota | 1 |")[1])
        self.assertIn("O limite novo é 0.950", texto)
        segunda = [r | {"redacao": 3 - r["redacao"]} for r in ajuste + nota]
        self.assertIn("O limite novo é 0.950", escrever(resumo([0.9, 0.95], 2, aprovada=True), segunda))
        for erro in ("veio o99 (3x)", "veio o98 (1x)"):
            self.assertIn(erro, texto)

    def test_nenhuma_serve_errada_nao_conta(self):
        nota = registros("nota", 1)
        next(r for r in nota if r["escolha"] != "outra")["escolha"] = "outra"
        texto = escrever(resumo([0.9], 1), registros("ajuste", 1) + nota)
        self.assertIn("| nota | 1 | 0.900 | 180 | 99.4%", texto)
        self.assertIn("| US$ 0.0180 | 45 de 45 |", texto.split("| nota | 1 |")[1])

    def test_redacao_sem_limite(self):
        # Erros com a maior confiança vista não deixam limite nenhum.
        erradas = [r | {"escolha": "o99", "confianca": 1.0} for r in registros("ajuste", 1)]
        texto = escrever(resumo([None, 0.9], None), erradas + registros("ajuste", 2))
        self.assertIn("| ajuste | 1 | inf | 180 | 0.0% |", texto)
        self.assertIn("Nenhuma redação cumpriu", texto)

    def test_limite_diferente_do_teste_nao_passa(self):
        for limites in ([0.1, 0.9], [0.9, 0.95], [0.9, None]):
            with self.assertRaises(SystemExit):
                escrever(resumo(limites, 2), registros("ajuste", 1, 0.1) + registros("ajuste", 2))

    def test_falha_fica_fora_do_limite(self):
        ajuste = registros("ajuste", 1)
        for r in ajuste[:2]:
            r |= {"falha": "SemRede"}
            del r["escolha"], r["confianca"]
        self.assertIn("| ajuste | 1 | 0.900 | 180 | 98.9%", escrever(resumo([0.9], None), ajuste))

    def test_medicao_que_parou_nao_conclui(self):
        texto = escrever({"gasto": GASTO, "decisao": {"falha": "parou no teto de gasto"}}, registros("ajuste", 1))
        self.assertIn("**Sem conclusão:** parou no teto de gasto. Foram 180 chamadas.", texto)


if __name__ == "__main__":
    unittest.main()
