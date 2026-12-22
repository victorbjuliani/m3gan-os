"""Roda o conferidor numa cópia sintética, com a lista tirada do próprio Git."""

import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name("conferir_vendor.py")


class ConferirVendor(unittest.TestCase):
    def setUp(self):
        temporaria = tempfile.TemporaryDirectory()
        self.addCleanup(temporaria.cleanup)
        self.raiz = Path(temporaria.name)
        self.copia = self.raiz / "vendor/freefall"
        (self.copia / "pasta").mkdir(parents=True)
        (self.raiz / "ferramentas").mkdir()
        shutil.copy(SCRIPT, self.raiz / "ferramentas")
        (self.copia / "LICENSE").write_bytes(b"MIT\r\n")
        (self.copia / "pasta/teste.sh").write_bytes(b"#!/bin/sh\n")
        (self.copia / "pasta/teste.sh").chmod(0o755)

        def git(*args):
            return subprocess.check_output(["git", "-C", self.copia, *args], text=True)

        git("init", "-q")
        git("-c", "core.autocrlf=false", "add", "-A")
        self.lista = self.raiz / "vendor/freefall.lista"
        self.lista.write_text(git("ls-tree", "-r", git("write-tree").strip()))
        shutil.rmtree(self.copia / ".git")

    def conferir(self):
        script = self.raiz / "ferramentas/conferir_vendor.py"
        return subprocess.run([sys.executable, script], capture_output=True, text=True)

    def exigir_falha(self, trecho):
        saida = self.conferir()
        self.assertEqual(saida.returncode, 1, saida)
        self.assertIn(trecho, saida.stdout)

    def test_copia_identica_passa(self):
        saida = self.conferir()
        self.assertEqual(saida.returncode, 0, saida)
        self.assertIn("2 arquivos", saida.stdout)

    def test_um_byte_alterado_falha(self):
        (self.copia / "LICENSE").write_bytes(b"MIT\n\n")
        self.exigir_falha("mudou: LICENSE")

    def test_arquivo_a_menos_falha(self):
        (self.copia / "pasta/teste.sh").unlink()
        self.exigir_falha("sumiu: pasta/teste.sh")

    def test_arquivo_a_mais_falha(self):
        (self.copia / "pasta/.oculto").write_bytes(b"")
        self.exigir_falha("sem registro: pasta/.oculto")

    def test_permissao_de_execucao_perdida_falha(self):
        (self.copia / "pasta/teste.sh").chmod(0o644)
        self.exigir_falha("mudou: pasta/teste.sh")

    def test_link_no_lugar_do_arquivo_falha(self):
        fora = self.raiz / "LICENSE"
        (self.copia / "LICENSE").rename(fora)
        (self.copia / "LICENSE").symlink_to(fora)
        self.exigir_falha("mudou: LICENSE")

    def test_link_para_pasta_a_mais_falha(self):
        (self.copia / "atalho").symlink_to(self.raiz)
        self.exigir_falha("sem registro: atalho")

    def test_lista_vazia_falha(self):
        self.lista.write_text("")
        shutil.rmtree(self.copia)
        self.exigir_falha("lista vazia")


if __name__ == "__main__":
    unittest.main()
