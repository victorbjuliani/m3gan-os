"""Confere num Mac da CI a proteção do app de voz, o microfone e a remoção de docs/provas/voz.md.

Uso: ensaio.py <ProvaVoz.app>. Só para a CI: escreve na lista de permissões do macOS e põe o app em
/Applications. Ninguém fala com o app aqui: a transcrição fica para um Mac de verdade.
"""

import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from comum import codigo_entra, liberar, permissoes, rodar  # noqa: E402

RAIZ = Path(__file__).resolve().parents[3]
APP = Path("/Applications/ProvaVoz.app")
ASSINAR = ["codesign", "--force", "--options", "runtime,library", "--sign", "-"]
MICROFONE = """
import AVFoundation
let resposta = URL(fileURLWithPath: CommandLine.arguments[1])
AVCaptureDevice.requestAccess(for: .audio) { try! Data("\\($0)".utf8).write(to: resposta) }
Thread.sleep(forTimeInterval: 8)
"""


def macos_pergunta(app, pasta, *declaracoes):
    """Troca o programa do app por um que só pede o microfone. O macOS mostra a pergunta, e ninguém
    responde, ou nega na hora, sem perguntar."""
    sonda = pasta / "sonda/ProvaVoz.app"
    shutil.rmtree(sonda.parent, ignore_errors=True)
    sonda.parent.mkdir()
    rodar("ditto", app, sonda)
    (pasta / "main.swift").write_text(MICROFONE)
    rodar("swiftc", "-o", sonda / "Contents/MacOS/ProvaVoz", pasta / "main.swift")
    rodar(*ASSINAR, *declaracoes, sonda)
    resposta = pasta / "resposta"
    resposta.unlink(missing_ok=True)
    rodar("open", "-W", "-n", sonda, "--args", resposta)
    assert not resposta.exists() or resposta.read_text() == "false", resposta.read_text()
    return not resposta.exists()


def main(app):
    assert os.environ.get("CI"), "este ensaio mexe nas permissões do Mac: só na CI"
    pasta = Path(tempfile.mkdtemp())
    shutil.rmtree(APP, ignore_errors=True)
    rodar("ditto", app, APP)

    sem_protecao = pasta / "ProvaVoz.app"
    rodar("ditto", app, sem_protecao)
    rodar("codesign", "--force", "--sign", "-", sem_protecao)
    assert codigo_entra(sem_protecao, pasta), "a tentativa não funciona nem sem proteção"
    assert not codigo_entra(APP, pasta), "outro programa pôs código dentro do app"
    print("ok: outro programa não põe código dentro do app")

    declaracoes = ["--entitlements", RAIZ / "provas/voz/microfone.entitlements"]
    assert permissoes("prova-voz") == 0
    assert not macos_pergunta(app, pasta), "a declaração do microfone não faz diferença"
    assert macos_pergunta(app, pasta, *declaracoes), "o macOS negou o microfone sem perguntar"
    print("ok: com a declaração, o macOS pergunta sobre o microfone; sem ela, nega na hora")

    liberar("Microphone", APP, pasta)
    rodar("open", APP)
    time.sleep(5)
    aberto = rodar("pgrep", "-x", "ProvaVoz")
    time.sleep(15)
    assert rodar("pgrep", "-x", "ProvaVoz") == aberto, "o app fechou sozinho"
    print("ok: o app abre e continua aberto")
    rodar("pkill", "-x", "ProvaVoz")
    time.sleep(2)

    guia = (RAIZ / "docs/provas/voz.md").read_text(encoding="utf-8")
    remover = re.search(r"^## 5\. Remover.*?```sh\n(.*?)```", guia, re.S | re.M).group(1)
    identidade = rodar("plutil", "-extract", "CFBundleIdentifier", "raw", APP / "Contents/Info.plist").strip()
    assert permissoes("prova-voz") == 1
    subprocess.run(["zsh", "-f", "-c", remover])
    preferencias = subprocess.run(["defaults", "read", identidade], capture_output=True).returncode == 0
    assert not APP.exists() and not preferencias and permissoes("prova-voz") == 0
    print("ok: o passo 5 tira as permissões, as preferências e o app")


main(Path(sys.argv[1]).resolve())
