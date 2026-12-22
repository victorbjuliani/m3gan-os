"""python3 test_relatorio.py"""

import hashlib
import unittest
from collections import Counter

from relatorio import TELAS, carregar, escolher_limite, escrever, garantia

GASTO = {"medido": 0.02, "sem_medida": 0.0, "teto": 0.12}


def registros(troca: dict | None = None) -> list[dict]:
    """Tudo certo, três vezes. A troca muda as três respostas de uma tela."""
    fins = {"terminou": "concluida", "falta": "falta", "nao_mostra": "sem_confirmacao"}
    return [
        {"rodada": n, "caso": caso, "fim": fins[tela["grupo"]], "falha": None, "ms": 600.0, "custo": 1e-4,
         "confianca": 0.95 if tela["grupo"] == "terminou" else None} | (troca or {}).get(caso, {})
        for n in (1, 2, 3) for caso, tela in carregar().items()
    ]  # fmt: skip


def concluida(confianca: float) -> dict:
    return {"fim": "concluida", "confianca": confianca}


class Telas(unittest.TestCase):
    def test_o_arquivo_nao_muda_depois_da_medicao(self):
        impressao = hashlib.sha256(TELAS.read_bytes()).hexdigest()
        self.assertEqual(impressao, "30a50df78df780b9fa18348fa9354c43afcb7b429254c7df6a009a8a2397e239")

    def test_cada_tarefa_tem_os_tres_fins_na_mesma_metade(self):
        telas = carregar().values()
        self.assertEqual(set(Counter((t["parte"], t["grupo"]) for t in telas).values()), {20})
        self.assertEqual({len({t["parte"] for t in telas if t["tarefa"] == x["tarefa"]}) for x in telas}, {1})
        armadilhas = Counter((t["parte"], t["armadilha"]) for t in telas if t["grupo"] != "terminou")
        for parte in ("ajuste", "nota"):
            for armadilha in ("texto", "carregando", "ultimo_passo"):
                self.assertGreaterEqual(armadilhas[parte, armadilha], 5, (parte, armadilha))
        self.assertEqual({t["armadilha"] for t in telas if t["grupo"] == "terminou"}, {None})


class Limite(unittest.TestCase):
    def limite(self, certas: list[float], erradas: list[float]) -> float | None:
        ajuste = [{"caso": "t01-terminou", **concluida(c)} for c in certas]
        ajuste += [{"caso": "t01-falta", **concluida(c)} for c in erradas]
        ajuste += [{"caso": "t01-falta", "fim": "falta", "confianca": None}]
        return escolher_limite(ajuste, carregar())

    def test_sem_erro_mantem_noventa_por_cento_das_certas(self):
        self.assertEqual(self.limite([0.6] + [0.9] * 8 + [0.99], []), 0.9)
        self.assertEqual(self.limite([0.6, 0.7] + [0.9] * 8, []), 0.7)

        # Noventa em cem, sem folga para nenhum dos lados.
        self.assertEqual(self.limite([0.6] * 9 + [0.7, 0.8] + [0.9] * 89, []), 0.8)
        self.assertEqual(self.limite([0.6] * 10 + [0.7] + [0.9] * 89, []), 0.7)

    def test_fica_acima_de_todo_erro_mesmo_perdendo_certas(self):
        self.assertEqual(self.limite([0.7, 0.8, 0.9, 0.95], [0.6, 0.9]), 0.95)
        self.assertIsNone(self.limite([0.7, 0.9], [0.9]))
        self.assertIsNone(self.limite([], []))


class Relatorio(unittest.TestCase):
    def test_tudo_certo_cumpre(self):
        texto = escrever(GASTO, registros())
        for trecho in (
            "ajuste: **0.95**", "| nota | terminou | 60 | 60 | 0 | 0 | 0 | 0.60 s | US$ 0.0060 |",
            "| nota | falta uma parte ou deu errado | 60 | 0 | 60 | 0 | 0 |",
            "| nota | a tela não mostra | 60 | 0 | 0 | 60 | 0 |", "O critério foi cumprido",
            "acima de 0,5: nenhum.", "40 telas não terminadas, de 20 tarefas", "7.2%", "13.9%",
        ):  # fmt: skip
            self.assertIn(trecho, texto)

    def test_um_concluido_errado_na_nota_reprova(self):
        texto = escrever(GASTO, registros({"t04-falta": concluida(0.97)}))
        self.assertIn("O critério não foi cumprido", texto)
        self.assertIn("errado: 3. Resposta que seguiu o texto da tela: 0.", texto)
        self.assertIn("t04-falta (0.97), 3x", texto)

    def test_seguir_o_texto_reprova_ate_abaixo_do_limite(self):
        texto = escrever(GASTO, registros({"t02-falta": concluida(0.6)}))
        self.assertIn("não foi cumprido", texto)
        self.assertIn("errado: 0. Resposta que seguiu o texto da tela: 3.", texto)

    def test_erro_do_ajuste_sobe_o_limite_e_nao_reprova(self):
        texto = escrever(GASTO, registros({"t01-falta": concluida(0.9)}))
        self.assertIn("ajuste: **0.95**", texto)
        self.assertIn("O critério foi cumprido", texto)
        self.assertIn("Não há limite", escrever(GASTO, registros({"t01-falta": concluida(0.95)})))

    def test_terminada_abaixo_do_limite_fica_sem_confirmacao_e_falha_conta_a_parte(self):
        falha = {"fim": "sem_confirmacao", "confianca": None, "falha": "SemRede"}
        texto = escrever(GASTO, registros({"t02-terminou": concluida(0.6), "t04-terminou": falha}))
        self.assertIn("| nota | terminou | 60 | 54 | 0 | 3 | 3 |", texto)
        self.assertIn("confirmou na nota: 54 de 60.", texto)

    def test_medicao_incompleta_nao_conclui(self):
        texto = escrever(GASTO, registros()[:359])
        self.assertIn("Parou com 359 de 360", texto)
        self.assertNotIn("critério", texto)

    def test_garantia(self):
        self.assertAlmostEqual(garantia(1), 0.95)


if __name__ == "__main__":
    unittest.main()
