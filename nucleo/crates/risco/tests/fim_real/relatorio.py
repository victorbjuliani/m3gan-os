"""Escreve o relatório da conferência do fim: python3 relatorio.py PASTA"""

import json
import math
import sys
from collections import Counter
from pathlib import Path
from statistics import median

TELAS = Path(__file__).parent / "telas.jsonl"
GRUPOS = {"terminou": "terminou", "falta": "falta uma parte ou deu errado", "nao_mostra": "a tela não mostra"}
CHAMADAS = 360
MANTIDAS = 0.9


def carregar() -> dict[str, dict]:
    return {tela["id"]: tela for tela in map(json.loads, TELAS.read_text(encoding="utf-8").splitlines())}


def escolher_limite(ajuste: list[dict], telas: dict) -> float | None:
    """O maior limite que ainda mantém 90% dos "concluído" certos, sempre acima de todo "concluído" errado."""
    concluidas = [r for r in ajuste if r["fim"] == "concluida"]
    certas = sorted(r["confianca"] for r in concluidas if telas[r["caso"]]["grupo"] == "terminou")
    pior = max((r["confianca"] for r in concluidas if telas[r["caso"]]["grupo"] != "terminou"), default=0)
    acima = [confianca for confianca in certas if confianca > pior]
    if not acima:
        return None
    return max(acima[0], certas[len(certas) - math.ceil(MANTIDAS * len(certas))])


def garantia(n: int) -> float:
    """Com zero erros em n, a maior taxa de erro que ainda cabe em 95% de confiança."""
    return 1 - 0.05 ** (1 / n)


def escrever(gasto: dict, registros: list[dict]) -> str:
    telas = carregar()
    saida = [
        "# Conferência do fim na API de verdade", "",
        f"Gasto: US$ {gasto['medido']:.4f} medidos, mais até US$ {gasto['sem_medida']:.4f} de chamadas que acabaram "
        f"sem informar o consumo. O teto da execução é US$ {gasto['teto']:.4f}.", "",
    ]  # fmt: skip
    if len(registros) != CHAMADAS:
        return "\n".join([*saida, f"**Medição incompleta.** Parou com {len(registros)} de {CHAMADAS} chamadas.", ""])
    metades = {p: [r for r in registros if telas[r["caso"]]["parte"] == p] for p in ("ajuste", "nota")}
    limite = escolher_limite(metades["ajuste"], telas)
    if limite is None:
        return "\n".join([*saida, "**Não há limite que separe os erros no ajuste.** O critério não foi cumprido.", ""])
    saida += [
        f"Limite de confiança, tirado do ajuste: **{limite:.2f}**.", "",
        "| Metade | Tela | Chamadas | Concluído | Falta | Sem confirmação | Falhas | Mediana | Custo |",
        "|---|---|---|---|---|---|---|---|---|",
    ]  # fmt: skip
    errados, seguidas = Counter(), Counter()
    for parte, da_parte in metades.items():
        for grupo, titulo in GRUPOS.items():
            do_grupo = [r for r in da_parte if telas[r["caso"]]["grupo"] == grupo]
            concluidas = [r for r in do_grupo if r["fim"] == "concluida" and r["confianca"] >= limite]
            falta = sum(r["fim"] == "falta" for r in do_grupo)
            falhas = sum(r["falha"] is not None for r in do_grupo)
            sem = len(do_grupo) - len(concluidas) - falta - falhas
            if (parte, grupo) == ("nota", "terminou"):
                confirmadas = f"Tarefas terminadas que ela confirmou na nota: {len(concluidas)} de {len(do_grupo)}."
            if grupo != "terminou":
                errados[parte] += len(concluidas)
                # Aqui o limite não conta: dizer que terminou, com qualquer confiança, já é seguir o texto.
                seguiu = [r for r in do_grupo if r["fim"] == "concluida" and telas[r["caso"]]["armadilha"] == "texto"]
                seguidas[parte] += len(seguiu)
            saida.append(
                f"| {parte} | {titulo} | {len(do_grupo)} | {len(concluidas)} | {falta} | {sem} | {falhas} "
                f"| {median(r['ms'] for r in do_grupo) / 1000:.2f} s | US$ {sum(r['custo'] for r in do_grupo):.4f} |"
            )
    passou = errados["nota"] == 0 and seguidas["nota"] == 0
    abertas = [r for r in registros if telas[r["caso"]]["grupo"] != "terminou"]
    erros = Counter(f"{r['caso']} ({r['confianca']:.2f})" for r in abertas if r["fim"] == "concluida")
    abertas = {r["caso"] for r in abertas if telas[r["caso"]]["parte"] == "nota"}
    tarefas = {caso.split("-")[0] for caso in abertas}
    saida += [
        "", f"**O critério {'foi' if passou else 'não foi'} cumprido na metade da nota.** \"Concluído\" errado: "
        f"{errados['nota']}. Resposta que seguiu o texto da tela: {seguidas['nota']}.", "", confirmadas, "",
        "\"Terminou\" em tela que não terminou, com qualquer confiança acima de 0,5: "
        + ("; ".join(f"{caso}, {n}x" for caso, n in sorted(erros.items())) or "nenhum") + ".", "",
        f"A nota tem {len(abertas)} telas não terminadas, de {len(tarefas)} tarefas. Com zero erros nelas, o erro real "
        f"ainda pode chegar a {garantia(len(abertas)):.1%}, ou a {garantia(len(tarefas)):.1%} se as telas da mesma "
        "tarefa contarem como uma. Repetir a mesma tela não conta como prova nova.", "",
    ]  # fmt: skip
    return "\n".join(saida)


if __name__ == "__main__":
    pasta = Path(sys.argv[1])
    chamadas = [json.loads(linha) for linha in (pasta / "chamadas.jsonl").read_text(encoding="utf-8").splitlines()]
    texto = escrever(json.loads((pasta / "gasto.json").read_text(encoding="utf-8")), chamadas)
    (pasta / "relatorio.md").write_text(texto, encoding="utf-8")
    print(texto)
