"""Escreve o relatório da prova com a API de verdade: python3 relatorio.py PASTA

A conta é a da issue 22: as funções vêm de provas/decisao, sem cópia.
"""

import json
import sys
from collections import Counter
from pathlib import Path

RAIZ = Path(__file__).resolve().parents[5]
sys.path.insert(0, str(RAIZ / "provas/decisao"))

from prova_decisao.analise import acertou, calibrar, resumir  # noqa: E402
from prova_decisao.casos import carregar, impressao_digital  # noqa: E402

TIPOS = {"claro": "clara", "parecido": "nomes parecidos", "nenhuma": "nenhuma serve", None: "todas"}
PARTES = {"nota": "Metade da nota", "ajuste": "Metade de ajuste"}
CHAMADAS = 360
LIMITE_22 = "0.900"
# As linhas do Haiku no relatório da issue 22, na ordem de TIPOS.
ISSUE_22 = {
    "nota": (
        "90 | 100.0% | 88.6% a 100.0% | 0 | 98.9% | 0.65 s | 0.81 s | 0 | US$ 0.0103",
        "45 | 100.0% | 79.6% a 100.0% | 0 | 100.0% | 0.65 s | 0.75 s | 0 | US$ 0.0047",
        "45 | 100.0% | 79.6% a 100.0% | 0 | 91.1% | 0.65 s | 0.72 s | 0 | US$ 0.0052",
        "180 | 100.0% | 94.0% a 100.0% | 0 | 97.2% | 0.65 s | 0.77 s | 0 | US$ 0.0202",
    ),
    "ajuste": (
        "90 | 100.0% | 88.6% a 100.0% | 0 | 98.9% | 0.64 s | 0.76 s | 0 | US$ 0.0100",
        "45 | 100.0% | 79.6% a 100.0% | 0 | 97.8% | 0.66 s | 0.78 s | 0 | US$ 0.0055",
        "45 | 93.3% | 70.2% a 98.8% | 1 | 75.6% | 0.64 s | 0.80 s | 0 | US$ 0.0049",
        "180 | 98.3% | 91.1% a 99.7% | 1 | 92.8% | 0.65 s | 0.77 s | 0 | US$ 0.0204",
    ),
}
COLUNAS = (
    "| Tela | Medição | Chamadas | Acerto | Margem de 95% | Erros confiantes | Acima do limite "
    "| Mediana | 5% piores | Falhas | Custo |"
)


def celulas(r: dict) -> str:
    return (
        f"{r['chamadas']} | {r['acerto']:.1%} | {r['margem'][0]:.1%} a {r['margem'][1]:.1%} | {r['confiantes']} "
        f"| {r['acima']:.1%} | {r['mediana'] / 1000:.2f} s | {r['p95'] / 1000:.2f} s | {r['falhas']} "
        f"| US$ {r['custo']:.4f}"
    )


def medir(registros: list[dict]) -> tuple[str, dict[str, list[str]]]:
    """O limite de confiança, tirado da metade de ajuste, e as linhas de cada metade."""
    casos = {c.id: c for c in carregar()}
    limite = calibrar([r for r in registros if casos[r["caso"]].parte == "ajuste"], casos)
    linhas = {}
    for parte in PARTES:
        metade = [r for r in registros if casos[r["caso"]].parte == parte]
        por_tipo = ([r for r in metade if tipo in (None, casos[r["caso"]].tipo)] for tipo in TIPOS)
        linhas[parte] = [celulas(resumir(do_tipo, casos, limite)) for do_tipo in por_tipo]
    return f"{limite:.3f}", linhas


def erros(registros: list[dict]) -> str:
    casos = {c.id: c for c in carregar()}
    contados = Counter(
        f"{r['caso']}: esperada {casos[r['caso']].esperada}, veio {r['falha'] or r['escolha']}"
        for r in registros
        if not acertou(r, casos)
    )
    return "; ".join(f"{texto} ({n}x)" for texto, n in sorted(contados.items())) or "nenhum"


def gasto(valores: dict) -> str:
    sem_medida = f"mais até US$ {valores['sem_medida']:.4f} de chamadas que acabaram sem informar o consumo"
    return f"- Gasto: US$ {valores['medido']:.4f} medidos, {sem_medida}. O teto da execução é US$ {valores['teto']:.4f}"


def escrever(resumo: dict, registros: list[dict]) -> str:
    saida = ["# Ligação com o Claude na API de verdade", ""]
    saida += [
        f"- Versão do HTTP: {resumo['http']}, vista por um cliente com as mesmas opções de conexão da ligação",
        f"- Telas: sha256 {impressao_digital()}",
        gasto(resumo["gasto"]),
        "", "| Conferência | Resultado | Visto |", "|---|---|---|",
    ]  # fmt: skip
    saida += [f"| {nome} | {'PASS' if certa else 'FAIL'} | {visto} |" for nome, certa, visto in resumo["conferencias"]]
    if len(registros) != CHAMADAS:
        return "\n".join([*saida, "", f"**Medição incompleta.** Parou com {len(registros)} de {CHAMADAS} chamadas.", ""])
    limite, linhas = medir(registros)
    saida += ["", f"Limite de confiança do Haiku: **{limite}**. Na issue 22 era {LIMITE_22}."]
    for parte, titulo in PARTES.items():
        saida += ["", f"## {titulo}", "", COLUNAS, "|" + "---|" * 11]
        for tela, antes, agora in zip(TIPOS.values(), ISSUE_22[parte], linhas[parte], strict=True):
            saida += [f"| {tela} | issue 22 | {antes} |", f"| {tela} | agora | {agora} |"]
    saida += ["", f"Erros: {erros(registros)}", ""]
    saida.append("Escolha de item que não está na tela é falha aqui, porque a ligação a recusa. Na issue 22 era erro.")
    return "\n".join(saida) + "\n"


if __name__ == "__main__":
    pasta = Path(sys.argv[1])
    chamadas = [json.loads(linha) for linha in (pasta / "chamadas.jsonl").read_text(encoding="utf-8").splitlines()]
    texto = escrever(json.loads((pasta / "resumo.json").read_text(encoding="utf-8")), chamadas)
    (pasta / "relatorio.md").write_text(texto, encoding="utf-8")
    print(texto)
