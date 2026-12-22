//! Os mesmos casos que os estados tinham em Swift, na PR 21.

use estados::{Cor, Estado, Evento, Passo, TransicaoInvalida, merece_aviso_falado};

use Cor::{Amarelo, Osso, Vermelho};
use Estado::*;
use Evento::*;

fn passo(atual: u32) -> Passo {
    Passo::novo(atual, 3).unwrap()
}

fn estados() -> [Estado; 9] {
    [
        Esperando,
        Ouvindo,
        Pensando,
        Trabalhando(passo(1)),
        PedindoConfirmacao,
        ConferindoNaTela,
        Concluido,
        SemConfirmacao,
        Travou,
    ]
}

fn eventos() -> [Evento; 10] {
    [
        Ouvir,
        Pensar,
        Trabalhar(passo(2)),
        PedirConfirmacao,
        Confirmar(passo(2)),
        Conferir,
        TerminarConferencia { com_prova: true },
        TerminarConferencia { com_prova: false },
        Travar,
        Parar,
    ]
}

/// Tudo o que é permitido. O que não está aqui precisa dar erro.
fn permitidas() -> Vec<(Estado, Evento, Estado)> {
    let (um, dois) = (passo(1), passo(2));
    vec![
        (Esperando, Ouvir, Ouvindo),
        //
        (Ouvindo, Pensar, Pensando),
        (Ouvindo, Travar, Travou),
        (Ouvindo, Parar, Esperando),
        //
        (Pensando, Ouvir, Ouvindo),
        (Pensando, Trabalhar(dois), Trabalhando(dois)),
        (Pensando, PedirConfirmacao, PedindoConfirmacao),
        (Pensando, Travar, Travou),
        (Pensando, Parar, Esperando),
        //
        (Trabalhando(um), Trabalhar(dois), Trabalhando(dois)),
        (Trabalhando(um), PedirConfirmacao, PedindoConfirmacao),
        (Trabalhando(um), Conferir, ConferindoNaTela),
        (Trabalhando(um), Travar, Travou),
        (Trabalhando(um), Parar, Esperando),
        //
        (PedindoConfirmacao, Confirmar(dois), Trabalhando(dois)),
        (PedindoConfirmacao, Travar, Travou),
        (PedindoConfirmacao, Parar, Esperando),
        //
        (
            ConferindoNaTela,
            TerminarConferencia { com_prova: true },
            Concluido,
        ),
        (
            ConferindoNaTela,
            TerminarConferencia { com_prova: false },
            SemConfirmacao,
        ),
        (ConferindoNaTela, Travar, Travou),
        (ConferindoNaTela, Parar, Esperando),
        //
        (Concluido, Ouvir, Ouvindo),
        (Concluido, Parar, Esperando),
        //
        (SemConfirmacao, Ouvir, Ouvindo),
        (SemConfirmacao, Conferir, ConferindoNaTela),
        (SemConfirmacao, Parar, Esperando),
        //
        (Travou, Ouvir, Ouvindo),
        (Travou, Pensar, Pensando),
        (Travou, Parar, Esperando),
    ]
}

#[test]
fn cada_estado_tem_o_rotulo_e_a_cor_aprovados_no_prototipo() {
    let casos = [
        (Esperando, "Esperando uma tarefa", Osso),
        (Ouvindo, "Ouvindo você", Osso),
        (Pensando, "Pensando", Amarelo),
        (Trabalhando(passo(2)), "Trabalhando, passo 2 de 3", Amarelo),
        (PedindoConfirmacao, "Esperando a sua resposta", Vermelho),
        (ConferindoNaTela, "Conferindo na tela", Amarelo),
        (Concluido, "Tarefa concluída", Osso),
        (SemConfirmacao, "Não consegui confirmar", Vermelho),
        (Travou, "Travei, preciso de você", Vermelho),
    ];
    for (estado, rotulo, cor) in casos {
        assert_eq!(estado.rotulo(), rotulo);
        assert_eq!(estado.cor(), cor, "{estado:?}");
    }
}

#[test]
fn passo_aceita_so_de_1_ate_o_total() {
    for (atual, total) in [(1, 1), (3, 3)] {
        let passo = Passo::novo(atual, total).unwrap();
        assert_eq!((passo.atual(), passo.total()), (atual, total));
    }
    for (atual, total) in [(0, 3), (4, 3), (0, 0)] {
        assert_eq!(Passo::novo(atual, total), None, "{atual} de {total}");
    }
}

#[test]
fn cada_par_de_estado_e_evento_segue_a_tabela_ou_da_erro() {
    let permitidas = permitidas();
    for estado in estados() {
        for evento in eventos() {
            let esperado = permitidas
                .iter()
                .find(|(de, com, _)| *de == estado && *com == evento)
                .map(|(_, _, para)| *para)
                .ok_or(TransicaoInvalida { estado, evento });
            assert_eq!(estado.depois(evento), esperado, "{estado:?} com {evento:?}");
        }
    }
}

#[test]
fn so_se_chega_a_concluido_com_prova_a_partir_da_conferencia() {
    for estado in estados() {
        for evento in eventos() {
            if estado.depois(evento) == Ok(Concluido) {
                assert_eq!(estado, ConferindoNaTela);
                assert_eq!(evento, TerminarConferencia { com_prova: true });
            }
        }
    }
}

#[test]
fn parar_vale_em_todo_estado_menos_esperando() {
    for estado in estados() {
        let esperado = (estado != Esperando).then_some(Esperando);
        assert_eq!(estado.depois(Parar).ok(), esperado, "{estado:?}");
    }
}

#[test]
fn fala_ao_comecar_pedir_confirmacao_terminar_e_travar() {
    let falados = [
        Trabalhando(passo(1)),
        PedindoConfirmacao,
        Concluido,
        SemConfirmacao,
        Travou,
    ];
    for de in estados() {
        for para in estados() {
            let esperado = de != para && falados.contains(&para);
            assert_eq!(merece_aviso_falado(de, para), esperado, "{de:?} {para:?}");
        }
    }
}

#[test]
fn mudar_de_passo_nao_e_comecar_de_novo() {
    assert!(!merece_aviso_falado(
        Trabalhando(passo(1)),
        Trabalhando(passo(2))
    ));
}
