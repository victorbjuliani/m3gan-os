"""Escreve o relatório das redações: python3 redacao.py PASTA. Refaz a conta do teste com as funções da issue 22."""

import json
import sys
from pathlib import Path

from relatorio import calibrar, carregar, celulas, erros, gasto, resumir

# O Haiku na issue 54, com a redação de antes. No fim, as "nenhuma serve" certas e acima do limite.
ISSUE_54 = {
    "ajuste": "180 | 96.1% | 87.8% a 98.8% | 0 | 73.3% | 0.66 s | 0.76 s | 0 | US$ 0.0101 | 2 de 41",
    "nota": "180 | 98.3% | 91.1% a 99.7% | 0 | 75.6% | 0.65 s | 0.73 s | 0 | US$ 0.0100 | 6 de 42",
}
COLUNAS = (
    "| Metade | Redação | Limite | Chamadas | Acerto | Margem de 95% | Erros confiantes | Acima do limite "
    "| Mediana | 5% piores | Falhas | Custo | Nenhuma serve, acima |\n" + "|---" * 13 + "|"
)


def escrever(resumo: dict, registros: list[dict]) -> str:
    casos, decisao = {c.id: c for c in carregar()}, resumo["decisao"]
    saida = ["# Redação da escolha", "", gasto(resumo["gasto"]), ""]
    if "falha" in decisao:
        return "\n".join([*saida, f"**Sem conclusão:** {decisao['falha']}. Foram {len(registros)} chamadas.", ""])
    saida += [*(f"{n}. {texto}" for n, texto in enumerate(resumo["redacoes"], 1)), "", COLUNAS]
    limites = [float("inf") if limite is None else limite for limite in decisao["limites"]]
    por = {}
    for r in registros:
        por.setdefault((casos[r["caso"]].parte, r["redacao"]), []).append(r)
    for parte, antes in ISSUE_54.items():
        saida.append(f"| {parte} | issue 54 | 0.900 | {antes} |")
        for n, limite in enumerate(limites, 1):
            if (da_vez := por.get((parte, n))) is None:
                continue
            piso = max(0.9, calibrar(da_vez, casos))
            acima_do_piso = (r["confianca"] for r in da_vez if not r["falha"] and r["confianca"] >= piso)
            if parte == "ajuste" and min(acima_do_piso, default=float("inf")) != limite:
                raise SystemExit(f"O limite da redação {n} não bate com o do teste.")
            certas = [r for r in da_vez if r.get("escolha") == "outra" == casos[r["caso"]].esperada]
            acima = f"{sum(r['confianca'] >= limite for r in certas)} de {len(certas)}"
            saida.append(f"| {parte} | {n} | {limite:.3f} | {celulas(resumir(da_vez, casos, limite))} | {acima} |")
    if (eleita := decisao["eleita"]) is None:
        return "\n".join([*saida, "", "**Nenhuma redação cumpriu o critério no ajuste.** O código não muda.", ""])
    fim = f"cumpriu o critério.** O limite novo é {limites[eleita - 1]:.3f}, para toda resposta."
    if not decisao["aprovada"]:
        fim = "não cumpriu o critério.** O código não muda, e o 0.900 vale só para resposta que aponta um item."
    saida += ["", f"**A redação {eleita} foi escolhida no ajuste e, na nota, {fim}", ""]
    return "\n".join([*saida, f"Erros da redação {eleita}: {erros(por['ajuste', eleita] + por['nota', eleita])}", ""])


if __name__ == "__main__":
    pasta = Path(sys.argv[1])
    chamadas = [json.loads(linha) for linha in (pasta / "chamadas.jsonl").read_text(encoding="utf-8").splitlines()]
    print(escrever(json.loads((pasta / "resumo.json").read_text(encoding="utf-8")), chamadas))
