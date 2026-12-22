"""python3 test_relatorio.py"""

import unittest

from relatorio import carregar, escrever, impressao_digital, medir

RESUMO = {
    "http": "HTTP/2.0", "gasto": {"medido": 0.04, "sem_medida": 0.01, "teto": 0.16},
    "conferencias": [["Escolha", True, "certa"], ["Plano em linhas", False, "de uma vez"]],
}  # fmt: skip


def registros(troca: dict | None = None) -> list[dict]:
    """Todas as telas certas, três vezes. A troca vale para a primeira tela de ajuste."""
    certos = [
        {"rodada": n, "caso": c.id, "falha": None, "escolha": c.esperada, "confianca": 0.8, "ms": 500.0, "custo": 1e-4}
        for n in (1, 2, 3)
        for c in carregar()
    ]
    primeira = next(c.id for c in carregar() if c.parte == "ajuste")
    return [r | (troca or {}) if r["caso"] == primeira else r for r in certos]


class Relatorio(unittest.TestCase):
    def test_as_telas_sao_as_da_issue_22(self):
        self.assertEqual(impressao_digital(), "c2112fae9e1a7ae901703148c36daff2ed58148531365370227f04c3eb404fcc")

    def test_mostra_as_conferencias_e_as_duas_medicoes(self):
        texto = escrever(RESUMO, registros())
        for trecho in (
            "HTTP/2.0", "| Escolha | PASS | certa |", "| Plano em linhas | FAIL | de uma vez |",
            "Haiku: **0.800**. Na issue 22 era 0.900", "Erros: nenhum",
            "| clara | agora | 90 |", "| nenhuma serve | agora | 45 |",
            "| todas | issue 22 | 180 | 98.3%", "| todas | agora | 180 | 100.0% | 94.0% a 100.0% | 0 | 100.0% | 0.50 s",
        ):  # fmt: skip
            self.assertIn(trecho, texto)

    def test_o_limite_sobe_acima_do_erro_confiante(self):
        erro = {"escolha": "o99", "confianca": 0.85}
        limite, linhas = medir(registros(erro))
        self.assertEqual(limite, "inf")
        self.assertIn("| 98.3% |", linhas["ajuste"][-1])
        self.assertIn("veio o99 (3x)", escrever(RESUMO, registros(erro)))

    def test_falha_conta_como_erro_e_fica_fora_do_tempo(self):
        _, linhas = medir(registros({"falha": "SemRede", "ms": 60_000.0}))
        self.assertIn("| 98.3% |", linhas["ajuste"][-1])
        self.assertIn("| 0.50 s | 0.50 s | 3 |", linhas["ajuste"][-1])

    def test_medicao_incompleta_nao_da_limite(self):
        texto = escrever(RESUMO, registros()[:359])
        self.assertIn("Parou com 359 de 360", texto)
        self.assertNotIn("Limite de confiança", texto)


if __name__ == "__main__":
    unittest.main()
