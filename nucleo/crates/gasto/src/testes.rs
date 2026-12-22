use std::fs;
use std::path::PathBuf;
use std::pin::pin;
use std::process::Command;
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::{Arc, Barrier, Mutex};
use std::task::{Context, Poll, Waker};
use std::thread;
use std::time::{Duration, Instant};

use modelo::{
    Configuracao, Desfecho, Escolha, Falha, Ficha, Fluxo, Futuro, Medicao, ModeloEscolhido,
    Modelos, Papel, Pedido, Pergunta, Preco, Provedor, Raciocinio, Tarifa, Tokens, Uso,
};
use rusqlite::Connection;

use crate::controle::dia_local;
use crate::livro::{ARQUIVO, Livro, PASSOS};
use crate::precos::TETO;
use crate::texto::dinheiro;
use crate::{Erro, Gasto, ModeloConhecido, Parcela, Passo, Periodos, Resumo};

const BARATO: &str = "barato";
const CARO: &str = "caro";
const SEM_PRECO: &str = "sem-preco";
const NOVO: &str = "nunca-visto";

const fn tarifa(entrada: u64, cache_gravado: u64, cache_lido: u64, saida: u64) -> Tarifa {
    Tarifa {
        entrada,
        cache_gravado,
        cache_lido,
        saida,
    }
}

/// O preço do barato muda acima de 100 mil tokens de entrada.
const PRECO_BARATO: Preco = Preco {
    normal: tarifa(100, 125, 10, 500),
    longo: Some((100_000, tarifa(500, 625, 50, 2_500))),
};
const PRECO_CARO: Preco = Preco {
    normal: tarifa(2_000, 2_500, 100, 10_000),
    longo: None,
};

/// A previsão é de 20.000 tokens de entrada e 4.000 de saída no plano, 2.000 e 100 na escolha.
const PLANO_BARATO: u64 = 20_000 * 100 + 4_000 * 500;
const PLANO_CARO: u64 = 20_000 * 2_000 + 4_000 * 10_000;
const ESCOLHA_BARATA: u64 = 2_000 * 100 + 100 * 500;

fn conhecido(provedor: &str, nome: &str, preco: Option<Preco>) -> ModeloConhecido {
    ModeloConhecido {
        provedor: provedor.into(),
        nome: nome.into(),
        papeis: vec![Papel::Plano, Papel::Escolha],
        preco,
    }
}

fn modelos() -> Vec<ModeloConhecido> {
    vec![
        conhecido("um", BARATO, Some(PRECO_BARATO)),
        conhecido("dois", CARO, Some(PRECO_CARO)),
        conhecido("dois", SEM_PRECO, None),
    ]
}

/// Uma pasta vazia, apagada no fim do teste.
struct Pasta(PathBuf);

impl Pasta {
    fn nova() -> Self {
        static PROXIMA: AtomicU32 = AtomicU32::new(0);
        let numero = PROXIMA.fetch_add(1, Ordering::Relaxed);
        let nome = format!("m3gan-gasto-{}-{numero}", std::process::id());
        let pasta = std::env::temp_dir().join(nome);
        fs::create_dir(&pasta).unwrap();
        Self(pasta)
    }

    fn arquivo(&self) -> PathBuf {
        self.0.join(ARQUIVO)
    }

    /// Copia o banco e o diário dele, como estão no disco com o app aberto.
    fn copiar_para(&self, outra: &Self) {
        for item in fs::read_dir(&self.0).unwrap() {
            let item = item.unwrap();
            fs::copy(item.path(), outra.0.join(item.file_name())).unwrap();
        }
    }
}

impl Drop for Pasta {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

type Dia = Arc<Mutex<String>>;

fn abrir_no_dia(pasta: &Pasta, dia: &Dia) -> Gasto {
    let dia = dia.clone();
    let hoje = Box::new(move |_: &Connection| Ok(dia.lock().unwrap().clone()));
    Gasto::abrir_com(&pasta.0, modelos(), hoje).unwrap()
}

/// Abre com um limite que os testes da soma não alcançam.
fn abrir_sem_aperto(pasta: &Pasta, lista: Vec<ModeloConhecido>) -> Gasto {
    let gasto = Gasto::abrir(&pasta.0, lista).unwrap();
    gasto.definir_limite(TETO, 1).unwrap();
    gasto
}

/// Um gasto aberto num dia que o teste muda.
struct Cena {
    gasto: Gasto,
    dia: Dia,
    pasta: Pasta,
}

impl Cena {
    fn nova() -> Self {
        let (pasta, dia) = (Pasta::nova(), Dia::default());
        *dia.lock().unwrap() = "2026-12-22".into();
        let gasto = abrir_no_dia(&pasta, &dia);
        gasto.definir_limite(TETO, 1).unwrap();
        Self { gasto, dia, pasta }
    }

    fn mudar_dia(&self, dia: &str) {
        *self.dia.lock().unwrap() = dia.into();
    }

    fn passo(&self, papel: Papel, modelo: &str) -> Passo {
        self.gasto.comecar_passo(papel, modelo).unwrap()
    }

    /// Uma chamada concluída com este custo.
    fn gastar(&self, modelo: &str, custo: u64) {
        let passo = self.passo(Papel::Plano, modelo);
        passo.medidor()(medida(modelo, custo));
    }

    fn resumo(&self) -> Resumo {
        self.gasto.resumo().unwrap()
    }

    /// O que o app encontra ao abrir de novo, se tivesse caído agora.
    fn depois_da_queda(&self) -> Resumo {
        let pasta = Pasta::nova();
        self.pasta.copiar_para(&pasta);
        drop(abrir_no_dia(&pasta, &self.dia));
        // A segunda abertura não pode contar a mesma reserva de novo.
        abrir_no_dia(&pasta, &self.dia).resumo().unwrap()
    }
}

fn uso(modelo: &str, papel: Papel, desfecho: Desfecho, tokens: Tokens, custo: Option<u64>) -> Uso {
    Uso {
        modelo: modelo.into(),
        papel,
        raciocinio: Raciocinio::Desligado,
        desfecho,
        tokens,
        ate_primeiro_token: None,
        total: Duration::ZERO,
        custo,
    }
}

fn medida(modelo: &str, custo: u64) -> Uso {
    let concluida = Desfecho::Concluida;
    uso(modelo, Papel::Plano, concluida, tokens(1, 1), Some(custo))
}

fn tokens(entrada: u64, saida: u64) -> Tokens {
    Tokens {
        entrada: Some(entrada),
        saida: Some(saida),
        ..Tokens::default()
    }
}

fn parcela(total: u64, estimado: u64) -> Parcela {
    Parcela { total, estimado }
}

// Soma

#[test]
fn soma_o_dia_e_o_mes_no_total_e_por_provedor() {
    let cena = Cena::nova();
    cena.mudar_dia("2026-12-01");
    cena.gastar(BARATO, 100);
    cena.mudar_dia("2026-12-22");
    cena.gastar(BARATO, 20);
    cena.gastar(BARATO, 3);
    cena.gastar(CARO, 4_000);

    let resumo = cena.resumo();
    assert_eq!(resumo.total.hoje, parcela(4_023, 0));
    assert_eq!(resumo.total.mes, parcela(4_123, 0));
    assert_eq!(resumo.provedores.len(), 2);
    assert_eq!(resumo.provedores["um"].hoje, parcela(23, 0));
    assert_eq!(resumo.provedores["um"].mes, parcela(123, 0));
    assert_eq!(resumo.provedores["dois"].hoje, parcela(4_000, 0));
    assert_eq!(resumo.provedores["dois"].mes, parcela(4_000, 0));
}

#[test]
fn o_mes_vira_no_dia_1() {
    let cena = Cena::nova();
    for (ultimo, primeiro) in [("2026-11-30", "2026-12-01"), ("2026-12-31", "2027-01-01")] {
        cena.mudar_dia(ultimo);
        cena.gastar(BARATO, 5);
        cena.mudar_dia(primeiro);
        assert_eq!(cena.resumo().total, Periodos::default());
        cena.gastar(BARATO, 7);
        assert_eq!(cena.resumo().total.mes, parcela(7, 0));
    }
}

#[test]
fn passo_que_atravessa_a_virada_conta_no_dia_em_que_comecou() {
    let cena = Cena::nova();
    cena.mudar_dia("2026-12-31");
    let passo = cena.passo(Papel::Plano, BARATO);
    cena.mudar_dia("2027-01-01");
    passo.medidor()(medida(BARATO, 9));
    assert_eq!(cena.resumo().total.mes, parcela(0, 0));
    cena.mudar_dia("2026-12-31");
    assert_eq!(cena.resumo().total.hoje, parcela(9, 0));
}

#[test]
fn relogio_que_volta_nao_esconde_o_gasto() {
    let cena = Cena::nova();
    cena.mudar_dia("2027-02-10");
    cena.gastar(BARATO, 8);
    cena.mudar_dia("2026-12-22");
    assert_eq!(cena.resumo().total.mes, parcela(8, 0));
    assert_eq!(cena.resumo().total.hoje, parcela(0, 0));
}

#[test]
fn o_dia_e_o_do_fuso_do_computador() {
    const FILHO: &str = "M3GAN_GASTO_MOSTRAR_DIA";
    if std::env::var_os(FILHO).is_some() {
        println!(
            "dia={}",
            dia_local(&Connection::open_in_memory().unwrap()).unwrap()
        );
        return;
    }
    // Entre estes dois fusos há sempre pelo menos um dia de diferença.
    let [leste, oeste] = ["XXX-14", "XXX+12"].map(|fuso| {
        let teste = "testes::o_dia_e_o_do_fuso_do_computador";
        let saida = Command::new(std::env::current_exe().unwrap())
            .args(["--exact", teste, "--nocapture"])
            .env(FILHO, "1")
            .env("TZ", fuso)
            .output()
            .unwrap();
        let saida = String::from_utf8(saida.stdout).unwrap();
        let (_, resto) = saida.split_once("dia=").expect(&saida);
        resto[..10].to_owned()
    });
    assert!(leste > oeste, "{leste} e {oeste}");
}

#[test]
fn abre_com_o_relogio_de_verdade() {
    let pasta = Pasta::nova();
    let gasto = abrir_sem_aperto(&pasta, modelos());
    let passo = gasto.comecar_passo(Papel::Plano, BARATO).unwrap();
    passo.medidor()(medida(BARATO, 6));
    assert_eq!(gasto.resumo().unwrap().total.mes, parcela(6, 0));
}

// Estimativa e preço

/// O valor lançado para uma chamada só.
fn valor(uso: Uso) -> Parcela {
    let cena = Cena::nova();
    let passo = cena.passo(uso.papel, &uso.modelo);
    passo.medidor()(uso);
    cena.resumo().total.mes
}

#[test]
fn chamada_sem_uso_informado_vira_estimativa() {
    let concluida = Desfecho::Concluida;
    let nada = Tokens::default();
    for (papel, modelo, previsto) in [
        (Papel::Plano, BARATO, PLANO_BARATO),
        (Papel::Plano, CARO, PLANO_CARO),
        (Papel::Escolha, BARATO, ESCOLHA_BARATA),
    ] {
        let achado = valor(uso(modelo, papel, concluida, nada, None));
        assert_eq!(achado, parcela(previsto, previsto), "{papel:?} {modelo}");
    }
    // O que foi informado vale, e só o resto é suposto.
    let so_entrada = Tokens {
        entrada: Some(50_000),
        ..nada
    };
    let so_saida = Tokens {
        saida: Some(10),
        ..nada
    };
    for (informado, previsto) in [
        (so_entrada, 50_000 * 100 + 4_000 * 500),
        (so_saida, 20_000 * 100 + 10 * 500),
    ] {
        let achado = valor(uso(BARATO, Papel::Plano, concluida, informado, None));
        assert_eq!(achado, parcela(previsto, previsto));
    }
}

#[test]
fn chamada_que_falhou_ou_foi_cancelada_vira_estimativa() {
    let falhas = [
        Falha::Recusa,
        Falha::LimiteDeUso,
        Falha::ChaveInvalida,
        Falha::SemCredito,
        Falha::SemRede,
        Falha::ServicoFora,
        Falha::Redirecionada,
        Falha::RespostaCortada,
        Falha::RespostaInvalida,
        Falha::PedidoInvalido,
        Falha::Configuracao,
    ];
    let interrompidas = falhas.map(Desfecho::Falhou);
    for desfecho in interrompidas.into_iter().chain([Desfecho::Cancelada]) {
        let sem_uso = uso(BARATO, Papel::Plano, desfecho, Tokens::default(), None);
        assert_eq!(valor(sem_uso), parcela(PLANO_BARATO, PLANO_BARATO));

        // Interrompida depois de a entrada chegar e antes de a saída ser conhecida.
        let so_entrada = Tokens {
            entrada: Some(30_000),
            ..Tokens::default()
        };
        let previsto = 30_000 * 100 + 4_000 * 500;
        let sem_saida = uso(BARATO, Papel::Plano, desfecho, so_entrada, None);
        assert_eq!(valor(sem_saida), parcela(previsto, previsto));

        // A saída contada até a interrupção pode ser menor que a cobrada.
        let pouca = uso(BARATO, Papel::Plano, desfecho, tokens(30_000, 1), Some(1));
        let previsto = 30_000 * 100 + 4_000 * 500;
        assert_eq!(valor(pouca), parcela(previsto, previsto));

        let muita = uso(
            BARATO,
            Papel::Plano,
            desfecho,
            tokens(30_000, 9_000),
            Some(1),
        );
        let previsto = 30_000 * 100 + 9_000 * 500;
        assert_eq!(valor(muita), parcela(previsto, previsto));
    }
}

#[test]
fn chamada_que_nao_foi_cobrada_nao_custa_nada() {
    let falhas = [Falha::SemConexao, Falha::LimiteDeUso].map(Desfecho::Falhou);
    let nada = Tokens::default();
    for (modelo, papel) in [(BARATO, Papel::Plano), (NOVO, Papel::Escolha)] {
        for desfecho in falhas {
            let achado = valor(uso(modelo, papel, desfecho, nada, Some(0)));
            assert_eq!(achado, parcela(0, 0), "{modelo} {desfecho:?}");
        }
    }
    // Com uso informado, a falha continua sendo uma estimativa.
    let zerados = uso(BARATO, Papel::Plano, falhas[1], tokens(0, 0), Some(0));
    assert_eq!(valor(zerados), parcela(4_000 * 500, 4_000 * 500));
}

#[test]
fn preco_desconhecido_vale_o_do_modelo_mais_caro() {
    for modelo in [SEM_PRECO, NOVO] {
        let concluida = Desfecho::Concluida;
        let achado = valor(uso(modelo, Papel::Plano, concluida, tokens(10, 20), None));
        let previsto = 10 * 2_000 + 20 * 10_000;
        assert_eq!(achado, parcela(previsto, previsto), "{modelo}");
    }
}

#[test]
fn modelo_fora_da_lista_tambem_e_somado() {
    let cena = Cena::nova();
    cena.gastar(NOVO, 11);
    assert_eq!(cena.resumo().provedores["desconhecido"].mes, parcela(11, 0));
    cena.gastar(SEM_PRECO, 12);
    assert_eq!(cena.resumo().provedores["dois"].mes, parcela(12, 0));
}

#[test]
fn a_estimativa_usa_o_cache_e_a_tarifa_de_pedido_longo() {
    let cancelada = Desfecho::Cancelada;
    let com_cache = |entrada| Tokens {
        cache_gravado: Some(30_000),
        cache_lido: Some(60_000),
        ..tokens(entrada, 5_000)
    };
    // Com 10.000 de entrada, o pedido tem os 100.000 da tarifa normal. Com mais um, passa.
    for (entrada, previsto) in [
        (
            10_000,
            10_000 * 100 + 30_000 * 125 + 60_000 * 10 + 5_000 * 500,
        ),
        (
            10_001,
            10_001 * 500 + 30_000 * 625 + 60_000 * 50 + 5_000 * 2_500,
        ),
    ] {
        let achado = valor(uso(
            BARATO,
            Papel::Plano,
            cancelada,
            com_cache(entrada),
            None,
        ));
        assert_eq!(achado, parcela(previsto, previsto));
    }
}

#[test]
fn sem_nenhum_preco_nao_abre() {
    let de_graca = Preco {
        normal: tarifa(0, 0, 0, 0),
        longo: None,
    };
    for preco in [None, Some(de_graca)] {
        let pasta = Pasta::nova();
        let aberto = Gasto::abrir(&pasta.0, vec![conhecido("um", BARATO, preco)]);
        assert!(matches!(aberto, Err(Erro::SemPreco)));
    }
}

#[test]
fn uso_absurdo_para_no_teto() {
    let cena = Cena::nova();
    let tudo = u64::MAX;
    let absurdos = Tokens {
        cache_gravado: Some(tudo),
        cache_lido: Some(tudo),
        ..tokens(tudo, tudo)
    };
    let absurdo = || uso(CARO, Papel::Plano, Desfecho::Cancelada, absurdos, None);
    let passo = cena.passo(Papel::Plano, CARO);
    passo.medidor()(absurdo());
    passo.medidor()(absurdo());
    assert_eq!(cena.resumo().total.mes, parcela(TETO, TETO));
    passo.medidor()(medida(CARO, tudo));
    assert_eq!(cena.resumo().total.mes, parcela(2 * TETO, TETO));
}

#[test]
fn reserva_absurda_para_no_teto() {
    let pasta = Pasta::nova();
    let enorme = Preco {
        normal: tarifa(u64::MAX, 0, 0, 0),
        longo: None,
    };
    let lista = || vec![conhecido("um", BARATO, Some(enorme))];
    let gasto = abrir_sem_aperto(&pasta, lista());
    let passo = gasto.comecar_passo(Papel::Plano, BARATO).unwrap();
    passo.mais_uma(Papel::Plano, BARATO).unwrap();
    passo.mais_uma(Papel::Plano, BARATO).unwrap();
    passo.medidor()(medida(BARATO, 1));

    // Sobram duas reservas no teto, somadas a uma estimativa que já existia.
    for _ in 0..2 {
        let copia = Pasta::nova();
        pasta.copiar_para(&copia);
        let depois = Gasto::abrir(&copia.0, lista()).unwrap();
        let mes = depois.resumo().unwrap().total.mes;
        assert_eq!(mes, parcela(TETO + 1, TETO));
        let cancelada = uso(
            BARATO,
            Papel::Plano,
            Desfecho::Cancelada,
            tokens(1, 1),
            None,
        );
        passo.medidor()(cancelada);
        passo.mais_uma(Papel::Plano, BARATO).unwrap();
    }
}

// Reserva, queda e reinício

#[test]
fn sobrevive_ao_reinicio() {
    let Cena { gasto, dia, pasta } = Cena::nova();
    let passo = gasto.comecar_passo(Papel::Plano, BARATO).unwrap();
    passo.medidor()(medida(BARATO, 40));
    let nada = Tokens::default();
    passo.medidor()(uso(BARATO, Papel::Escolha, Desfecho::Cancelada, nada, None));
    let antes = gasto.resumo().unwrap();
    drop((passo, gasto));
    let depois = abrir_no_dia(&pasta, &dia).resumo().unwrap();
    assert_eq!(depois, antes);
    assert_eq!(
        depois.total.mes,
        parcela(40 + ESCOLHA_BARATA, ESCOLHA_BARATA)
    );
}

#[test]
fn queda_no_meio_da_chamada_vira_estimativa() {
    let cena = Cena::nova();
    cena.gastar(BARATO, 1);
    let cancelada = Desfecho::Cancelada;
    let interrompida = uso(BARATO, Papel::Escolha, cancelada, tokens(0, 100), None);
    let passo = cena.passo(Papel::Escolha, BARATO);
    passo.medidor()(interrompida);

    let _aberto = cena.passo(Papel::Plano, BARATO);
    passo.mais_uma(Papel::Escolha, BARATO).unwrap();
    passo.mais_uma(Papel::Plano, CARO).unwrap();
    // Em andamento, ainda não aparece no resumo.
    assert_eq!(cena.resumo().total.mes, parcela(1 + 50_000, 50_000));

    let resumo = cena.depois_da_queda();
    let do_um = 50_000 + PLANO_BARATO + ESCOLHA_BARATA;
    assert_eq!(resumo.provedores["um"].mes, parcela(1 + do_um, do_um));
    assert_eq!(
        resumo.provedores["dois"].mes,
        parcela(PLANO_CARO, PLANO_CARO)
    );
}

#[test]
fn a_reserva_da_queda_fica_no_dia_do_passo() {
    let cena = Cena::nova();
    let _passo = cena.passo(Papel::Plano, BARATO);
    cena.mudar_dia("2026-12-23");
    let resumo = cena.depois_da_queda();
    assert_eq!(resumo.total.hoje, parcela(0, 0));
    assert_eq!(resumo.total.mes, parcela(PLANO_BARATO, PLANO_BARATO));
}

#[test]
fn chamada_medida_nao_conta_de_novo_na_queda() {
    let cena = Cena::nova();
    let passo = cena.passo(Papel::Plano, BARATO);
    passo.medidor()(medida(BARATO, 40));
    assert_eq!(cena.depois_da_queda().total.mes, parcela(40, 0));
}

#[test]
fn cada_medida_desfaz_so_a_reserva_dela() {
    let cena = Cena::nova();
    let outro = cena.passo(Papel::Plano, BARATO);
    let passo = cena.passo(Papel::Plano, BARATO);
    passo.mais_uma(Papel::Plano, BARATO).unwrap();
    passo.mais_uma(Papel::Escolha, BARATO).unwrap();
    passo.mais_uma(Papel::Plano, CARO).unwrap();
    let estimado = |cena: &Cena| cena.depois_da_queda().total.mes.estimado;
    let todas = 3 * PLANO_BARATO + ESCOLHA_BARATA + PLANO_CARO;
    assert_eq!(estimado(&cena), todas);

    let escolha = uso(
        BARATO,
        Papel::Escolha,
        Desfecho::Concluida,
        tokens(1, 1),
        Some(1),
    );
    passo.medidor()(escolha);
    let todas = todas - ESCOLHA_BARATA;
    assert_eq!(estimado(&cena), todas);
    // Uma das duas iguais.
    passo.medidor()(medida(BARATO, 1));
    assert_eq!(estimado(&cena), todas - PLANO_BARATO);
    passo.medidor()(medida(CARO, 1));
    assert_eq!(estimado(&cena), todas - PLANO_BARATO - PLANO_CARO);
    // Sem reserva, o valor entra do mesmo jeito.
    passo.medidor()(medida(CARO, 1));
    assert_eq!(estimado(&cena), todas - PLANO_BARATO - PLANO_CARO);
    assert_eq!(cena.resumo().provedores["dois"].mes, parcela(2, 0));

    // O fim de um passo não mexe no outro.
    drop(passo);
    assert_eq!(estimado(&cena), PLANO_BARATO);
    drop(outro);
    assert_eq!(estimado(&cena), 0);
}

#[test]
fn modelos_de_mesmo_preco_nao_trocam_de_reserva() {
    let pasta = Pasta::nova();
    let lista = vec![
        conhecido("um", BARATO, Some(PRECO_CARO)),
        conhecido("dois", CARO, Some(PRECO_CARO)),
    ];
    let gasto = abrir_sem_aperto(&pasta, lista.clone());
    let passo = gasto.comecar_passo(Papel::Plano, BARATO).unwrap();
    passo.mais_uma(Papel::Plano, CARO).unwrap();
    passo.medidor()(medida(CARO, 1));
    let copia = Pasta::nova();
    pasta.copiar_para(&copia);
    let resumo = Gasto::abrir(&copia.0, lista).unwrap().resumo().unwrap();
    assert_eq!(resumo.provedores["um"].mes, parcela(PLANO_CARO, PLANO_CARO));
    assert_eq!(resumo.provedores["dois"].mes, parcela(1, 0));
}

#[test]
fn a_reserva_vale_enquanto_houver_medidor() {
    let cena = Cena::nova();
    let passo = cena.passo(Papel::Plano, BARATO);
    let medidor = passo.medidor();
    drop(passo);
    let mes = cena.depois_da_queda().total.mes;
    assert_eq!(mes, parcela(PLANO_BARATO, PLANO_BARATO));
    drop(medidor);
    assert_eq!(cena.depois_da_queda().total.mes, parcela(0, 0));
}

#[test]
fn chamadas_simultaneas_sao_todas_somadas() {
    let cena = Cena::nova();
    let passo = cena.passo(Papel::Plano, BARATO);
    thread::scope(|tarefas| {
        for _ in 0..8 {
            tarefas.spawn(|| {
                for _ in 0..10 {
                    passo.mais_uma(Papel::Plano, BARATO).unwrap();
                    passo.medidor()(medida(BARATO, 3));
                    cena.gastar(CARO, 1);
                }
            });
        }
    });
    let resumo = cena.depois_da_queda();
    let sobra = PLANO_BARATO; // a primeira reserva do passo, que ninguém usou
    assert_eq!(resumo.provedores["um"].mes, parcela(240 + sobra, sobra));
    assert_eq!(resumo.provedores["dois"].mes, parcela(80, 0));
}

/// Faz toda gravação falhar, ou volta a aceitar.
fn disco_falha(gasto: &Gasto, falha: bool) {
    let livro = gasto.0.livro();
    livro
        .conexao
        .pragma_update(None, "query_only", falha)
        .unwrap();
}

#[test]
fn valor_que_nao_foi_gravado_fica_na_memoria_ate_gravar() {
    let cena = Cena::nova();
    let passo = cena.passo(Papel::Plano, BARATO);
    passo.mais_uma(Papel::Plano, CARO).unwrap();
    disco_falha(&cena.gasto, true);
    // Custa mais que o previsto, e a segunda nem tem reserva.
    let cancelada = uso(
        BARATO,
        Papel::Plano,
        Desfecho::Cancelada,
        tokens(1, 4_000),
        None,
    );
    passo.medidor()(medida(BARATO, 10 * PLANO_BARATO));
    passo.medidor()(cancelada);
    let estimado = 100 + 4_000 * 500;
    let esperado = parcela(10 * PLANO_BARATO + estimado, estimado);
    assert_eq!(cena.resumo().total.mes, esperado);
    assert_eq!(cena.resumo().total.hoje, esperado);
    assert_eq!(cena.resumo().provedores["um"].mes, esperado);
    cena.mudar_dia("2027-01-01");
    assert_eq!(cena.resumo().total.mes, parcela(0, 0));
    cena.mudar_dia("2026-12-23");
    assert_eq!(cena.resumo().total.hoje, parcela(0, 0));
    // Sem conseguir gravar, nenhuma chamada nova começa.
    assert!(matches!(
        passo.mais_uma(Papel::Plano, BARATO),
        Err(Erro::Banco(_))
    ));

    // A volta do disco grava tudo uma vez, na ordem, e não sobra reserva que ninguém usou.
    drop(passo);
    disco_falha(&cena.gasto, false);
    assert_eq!(cena.resumo().total.mes, esperado);
    assert_eq!(cena.resumo().total.mes, esperado);
    assert_eq!(cena.depois_da_queda().total.mes, esperado);
}

#[test]
fn a_gravacao_seguinte_leva_as_que_faltavam() {
    let nova_reserva = |cena: &Cena, passo: &Passo| {
        passo.mais_uma(Papel::Plano, CARO).unwrap();
        assert_eq!(
            cena.depois_da_queda().total.mes,
            parcela(40 + PLANO_CARO, PLANO_CARO)
        );
    };
    let nova_medida = |cena: &Cena, passo: &Passo| {
        passo.medidor()(medida(CARO, 2));
        assert_eq!(cena.depois_da_queda().total.mes, parcela(42, 0));
    };
    for seguinte in [&nova_reserva as &dyn Fn(&Cena, &Passo), &nova_medida] {
        let cena = Cena::nova();
        let passo = cena.passo(Papel::Plano, BARATO);
        disco_falha(&cena.gasto, true);
        passo.medidor()(medida(BARATO, 40));
        disco_falha(&cena.gasto, false);
        seguinte(&cena, &passo);
    }
}

#[test]
fn fim_do_passo_que_nao_foi_gravado_e_refeito_ao_fechar() {
    let Cena { gasto, dia, pasta } = Cena::nova();
    let passo = gasto.comecar_passo(Papel::Plano, CARO).unwrap();
    disco_falha(&gasto, true);
    drop(passo);
    disco_falha(&gasto, false);
    drop(gasto);
    let mes = abrir_no_dia(&pasta, &dia).resumo().unwrap().total.mes;
    assert_eq!(mes, parcela(0, 0));
}

#[test]
fn se_o_disco_nunca_volta_fica_a_reserva() {
    let cena = Cena::nova();
    cena.mudar_dia("2026-12-01");
    let passo = cena.passo(Papel::Plano, BARATO);
    disco_falha(&cena.gasto, true);
    passo.medidor()(medida(BARATO, 40));
    assert_eq!(cena.resumo().total.mes, parcela(40, 0));
    let mes = cena.depois_da_queda().total.mes;
    assert_eq!(mes, parcela(PLANO_BARATO, PLANO_BARATO));
}

#[test]
fn gravacao_pela_metade_e_desfeita() {
    let cena = Cena::nova();
    let mexer = |sql: &str| cena.gasto.0.livro().conexao.execute_batch(sql).unwrap();
    let passo = cena.passo(Papel::Plano, BARATO);
    mexer("ALTER TABLE gastos RENAME TO longe");
    passo.medidor()(medida(BARATO, 40));
    // As reservas ainda gravam, mas o gasto não: nenhuma chamada nova pode começar.
    assert!(matches!(
        passo.mais_uma(Papel::Plano, BARATO),
        Err(Erro::Banco(_))
    ));
    drop(passo);
    mexer("ALTER TABLE longe RENAME TO gastos");
    // A reserva só sai junto com a entrada do valor, e nem o fim do passo a leva antes.
    let mes = cena.depois_da_queda().total.mes;
    assert_eq!(mes, parcela(PLANO_BARATO, PLANO_BARATO));
}

#[test]
fn valor_recusado_no_fim_da_gravacao_tambem_fica_na_memoria() {
    let cena = Cena::nova();
    let mexer = |sql: &str| cena.gasto.0.livro().conexao.execute_batch(sql).unwrap();
    let passo = cena.passo(Papel::Plano, BARATO);
    // Cada comando dá certo e só o COMMIT falha, como num disco cheio.
    mexer(
        "PRAGMA foreign_keys = ON;
        CREATE TEMP TABLE pai (a INTEGER PRIMARY KEY);
        CREATE TEMP TABLE filho (a INTEGER REFERENCES pai DEFERRABLE INITIALLY DEFERRED);
        CREATE TEMP TRIGGER recusa AFTER INSERT ON gastos BEGIN INSERT INTO filho VALUES (1); END",
    );
    passo.medidor()(medida(BARATO, 40));
    assert_eq!(cena.resumo().total.mes, parcela(40, 0));
    let mes = cena.depois_da_queda().total.mes;
    assert_eq!(mes, parcela(PLANO_BARATO, PLANO_BARATO));

    mexer("DROP TRIGGER recusa");
    drop(passo);
    assert_eq!(cena.depois_da_queda().total.mes, parcela(40, 0));
}

#[test]
fn sem_gravar_a_reserva_o_passo_nao_comeca() {
    let cena = Cena::nova();
    let sql = "DROP TABLE reservas";
    cena.gasto.0.livro().conexao.execute_batch(sql).unwrap();
    let passo = cena.gasto.comecar_passo(Papel::Plano, BARATO);
    assert!(matches!(passo, Err(Erro::Banco(_))));
}

#[test]
fn panico_em_outra_thread_nao_derruba_a_medicao() {
    let cena = Cena::nova();
    let passo = cena.passo(Papel::Plano, BARATO);
    thread::scope(|tarefas| {
        let quebrar = tarefas.spawn(|| {
            let _livro = cena.gasto.0.livro();
            panic!("de propósito");
        });
        assert!(quebrar.join().is_err());
    });
    passo.medidor()(medida(BARATO, 40));
    assert_eq!(cena.resumo().total.mes, parcela(40, 0));
}

// Arquivo

#[test]
fn troca_de_versao_guarda_o_gasto() {
    let Cena { gasto, dia, pasta } = Cena::nova();
    let passo = gasto.comecar_passo(Papel::Plano, BARATO).unwrap();
    passo.medidor()(medida(BARATO, 40));
    drop((passo, gasto));

    let mais_novo = [PASSOS, &["CREATE TABLE extra (a INTEGER) STRICT"]].concat();
    for _ in 0..2 {
        let mut livro = Livro::abrir(&pasta.0, &mais_novo).unwrap();
        let mes = livro.mes("2026-12-22").unwrap();
        assert_eq!(mes.resumo.total.mes, parcela(40, 0));
        livro.conexao.prepare("SELECT a FROM extra").unwrap();
    }

    // O app antigo não mexe no arquivo do novo.
    let antes = fs::read(pasta.arquivo()).unwrap();
    let hoje = Box::new(dia_local);
    let antigo = Gasto::abrir_com(&pasta.0, modelos(), hoje);
    assert!(matches!(antigo, Err(Erro::VersaoMaisNova)));
    assert_eq!(fs::read(pasta.arquivo()).unwrap(), antes);
    drop(dia);
}

#[test]
fn atualizacao_que_falha_nao_muda_nada() {
    let pasta = Pasta::nova();
    // O primeiro passo falha num comando, e o segundo, só no COMMIT.
    for passo in [
        "CREATE TABLE extra (a INTEGER) STRICT; ERRO",
        "CREATE TABLE extra (a INTEGER PRIMARY KEY) STRICT;
        CREATE TABLE filho (a INTEGER REFERENCES extra DEFERRABLE INITIALLY DEFERRED) STRICT;
        INSERT INTO filho VALUES (1)",
    ] {
        assert!(Livro::abrir(&pasta.0, &[PASSOS, &[passo]].concat()).is_err());
    }
    let livro = Livro::abrir(&pasta.0, PASSOS).unwrap();
    assert!(livro.conexao.prepare("SELECT a FROM extra").is_err());
}

#[test]
fn segunda_copia_do_app_nao_abre() {
    let cena = Cena::nova();
    let _passo = cena.passo(Papel::Plano, BARATO);
    let segunda = Gasto::abrir(&cena.pasta.0, modelos());
    assert!(matches!(segunda, Err(Erro::Banco(_))));
}

#[test]
fn espera_a_outra_copia_do_app_fechar() {
    let Cena { gasto, pasta, .. } = Cena::nova();
    thread::scope(|tarefas| {
        tarefas.spawn(move || {
            thread::sleep(Duration::from_millis(300));
            drop(gasto);
        });
        assert!(Gasto::abrir(&pasta.0, modelos()).is_ok());
    });
}

#[test]
fn espera_a_outra_copia_por_1_segundo() {
    let cena = Cena::nova();
    let livro = cena.gasto.0.livro();
    let espera = livro
        .conexao
        .pragma_query_value(None, "busy_timeout", |l| l.get(0));
    assert_eq!(espera, Ok(1_000));
}

#[test]
fn gravar_nao_espera_o_disco() {
    let cena = Cena::nova();
    let livro = cena.gasto.0.livro();
    let ler = |nome| livro.conexao.pragma_query_value(None, nome, |l| l.get(0));
    assert_eq!(
        ler("journal_mode"),
        Ok(rusqlite::types::Value::Text("wal".into()))
    );
    assert_eq!(ler("synchronous"), Ok(rusqlite::types::Value::Integer(1)));
}

#[cfg(unix)]
#[test]
fn so_o_dono_le_o_arquivo() {
    use std::os::unix::fs::PermissionsExt;
    let cena = Cena::nova();
    let _passo = cena.passo(Papel::Plano, BARATO);
    let arquivos: Vec<_> = fs::read_dir(&cena.pasta.0).unwrap().collect();
    assert_eq!(arquivos.len(), 2, "o banco e o diário");
    for arquivo in arquivos {
        let modo = arquivo.unwrap().metadata().unwrap().permissions().mode();
        assert_eq!(modo & 0o777, 0o600);
    }
}

// Limite do mês

const DOLAR: u64 = 1_000_000_000;

impl Cena {
    /// Uma cena com este limite, já com um gasto.
    fn com_limite(limite: u64, gasto: u64) -> Self {
        let cena = Self::nova();
        cena.gastar(BARATO, gasto);
        cena.gasto.definir_limite(limite, 1).unwrap();
        cena
    }

    fn recusa(&self, papel: Papel, modelo: &str) -> Erro {
        self.gasto
            .comecar_passo(papel, modelo)
            .err()
            .expect("o passo foi aceito")
    }
}

#[test]
fn sem_limite_pergunta_antes_da_primeira_chamada() {
    let pasta = Pasta::nova();
    let gasto = Gasto::abrir(&pasta.0, modelos()).unwrap();
    assert_eq!(gasto.resumo().unwrap().limite, None);
    assert_eq!(gasto.aviso().unwrap(), None);
    let recusa = gasto.comecar_passo(Papel::Plano, BARATO).err().unwrap();
    assert!(matches!(recusa, Erro::SemLimite));
    assert_eq!(
        recusa.to_string(),
        "Antes de usar a IA paga, preciso saber quanto você quer gastar por mês, em dólares."
    );
    gasto.definir_limite(20 * DOLAR, 5).unwrap();
    assert_eq!(gasto.resumo().unwrap().limite, Some(20 * DOLAR));
    assert!(gasto.comecar_passo(Papel::Plano, BARATO).is_ok());
}

#[test]
fn limite_e_renovacao_fora_do_possivel_sao_recusados() {
    let cena = Cena::com_limite(20 * DOLAR, 0);
    for (limite, renovacao) in [(0, 1), (TETO + 1, 1), (DOLAR, 0), (DOLAR, 32)] {
        let recusa = cena.gasto.definir_limite(limite, renovacao);
        assert!(
            matches!(recusa, Err(Erro::AjusteInvalido)),
            "{limite} {renovacao}"
        );
    }
    assert_eq!(cena.resumo().limite, Some(20 * DOLAR));
    for (limite, renovacao) in [(1, 1), (TETO, 31)] {
        cena.gasto.definir_limite(limite, renovacao).unwrap();
        assert_eq!(cena.resumo().limite, Some(limite));
    }
}

#[test]
fn em_100_por_cento_nenhum_passo_comeca() {
    let limite = 20 * DOLAR;
    // O último pedido que cabe chega exatamente ao limite.
    let cena = Cena::com_limite(limite, limite - PLANO_BARATO);
    drop(cena.passo(Papel::Plano, BARATO));
    let cena = Cena::com_limite(limite, limite - PLANO_BARATO + 1);
    assert!(matches!(
        cena.recusa(Papel::Plano, BARATO),
        Erro::LimiteAtingido { percentual: 99, .. }
    ));
    let cena = Cena::com_limite(limite, limite + DOLAR);
    let recusa = cena.recusa(Papel::Escolha, BARATO);
    assert_eq!(
        recusa.to_string(),
        "Você já usou 105% do limite de US$ 20,00 deste mês, e este pedido passaria dele. Até o mês virar, só faço o que não precisa da IA, como abrir um app. Para continuar agora, aumente o limite nas configurações de gasto."
    );
    // Aumentar o limite libera na hora.
    cena.gasto.definir_limite(2 * limite, 1).unwrap();
    drop(cena.passo(Papel::Escolha, BARATO));
}

/// Quantas vezes repetir uma disputa entre threads. Uma trava solta só aparece em parte das
/// largadas, e com esta quantidade a falha é quase certa.
const LARGADAS: usize = 500;

/// Faz 8 threads pedirem ao mesmo tempo e devolve o que cada uma recebeu.
fn ao_mesmo_tempo<T: Send>(pedir: impl Fn() -> T + Sync) -> Vec<T> {
    let largada = Barrier::new(8);
    thread::scope(|tarefas| {
        let pedidos: Vec<_> = (0..8)
            .map(|_| {
                tarefas.spawn(|| {
                    largada.wait();
                    pedir()
                })
            })
            .collect();
        pedidos
            .into_iter()
            .map(|pedido| pedido.join().unwrap())
            .collect()
    })
}

#[test]
fn passos_ao_mesmo_tempo_nao_passam_juntos_do_limite() {
    let cena = Cena::com_limite(5 * PLANO_BARATO, 0);
    for _ in 0..LARGADAS {
        let pedidos = ao_mesmo_tempo(|| cena.gasto.comecar_passo(Papel::Plano, BARATO));
        let mut abertos = Vec::new();
        for pedido in pedidos {
            match pedido {
                Ok(passo) => abertos.push(passo),
                Err(recusa) => assert!(matches!(recusa, Erro::LimiteAtingido { .. })),
            }
        }
        assert_eq!(abertos.len(), 5);
        // Um passo que acaba sem gastar abre a vaga.
        abertos.pop();
        abertos.push(cena.passo(Papel::Plano, BARATO));
        cena.recusa(Papel::Plano, BARATO);
    }
}

#[test]
fn em_90_por_cento_o_modelo_mais_caro_sai() {
    let limite = 100 * DOLAR;
    let ate_90 = 90 * DOLAR - PLANO_CARO;
    let cena = Cena::com_limite(limite, ate_90 - 1);
    drop(cena.passo(Papel::Plano, CARO));

    let cena = Cena::com_limite(limite, ate_90);
    for modelo in [CARO, SEM_PRECO, NOVO] {
        let recusa = cena.recusa(Papel::Plano, modelo);
        assert!(
            matches!(recusa, Erro::ModeloCaro { percentual: 89 }),
            "{modelo}"
        );
        assert_eq!(
            recusa.to_string(),
            "Você já usou 89% do limite deste mês. Para não passar dele, parei de usar o modelo de IA mais caro."
        );
    }
    drop(cena.passo(Papel::Plano, BARATO));

    // Perto do fim, quem pediu o mais caro ainda ouve que há outro modelo.
    let cena = Cena::com_limite(limite, limite - PLANO_BARATO);
    assert!(matches!(
        cena.recusa(Papel::Plano, CARO),
        Erro::ModeloCaro { .. }
    ));
    drop(cena.passo(Papel::Plano, BARATO));
}

#[test]
fn so_sai_o_mais_caro_que_tem_substituto_no_papel() {
    let medio = Preco {
        normal: tarifa(1_000, 1_000, 1_000, 1_000),
        longo: None,
    };
    let so = |papel, nome, preco| ModeloConhecido {
        papeis: vec![papel],
        ..conhecido("um", nome, Some(preco))
    };
    let lista = vec![
        so(Papel::Plano, CARO, PRECO_CARO),
        so(Papel::Escolha, "medio", medio),
        so(Papel::Escolha, BARATO, PRECO_BARATO),
        so(Papel::Escolha, "caro-na-escolha", PRECO_CARO),
    ];
    let pasta = Pasta::nova();
    let gasto = Gasto::abrir(&pasta.0, lista).unwrap();
    gasto.definir_limite(10 * DOLAR, 1).unwrap();
    let passo = gasto.comecar_passo(Papel::Escolha, BARATO).unwrap();
    passo.medidor()(medida(BARATO, 9 * DOLAR));
    drop(passo);
    assert!(gasto.comecar_passo(Papel::Plano, CARO).is_ok());
    assert!(gasto.comecar_passo(Papel::Escolha, BARATO).is_ok());
    assert!(gasto.comecar_passo(Papel::Escolha, "medio").is_ok());
    let recusa = gasto.comecar_passo(Papel::Escolha, "caro-na-escolha").err();
    assert!(matches!(recusa, Some(Erro::ModeloCaro { percentual: 90 })));
}

#[test]
fn o_passo_em_andamento_termina_e_a_tarefa_diz_o_que_falta() {
    let cena = Cena::com_limite(2 * PLANO_BARATO, 0);
    let passo = cena.passo(Papel::Plano, BARATO);
    passo.medidor()(medida(BARATO, 2 * PLANO_BARATO));
    // O limite acabou no meio do passo, que ainda precisa de outra chamada.
    passo.mais_uma(Papel::Escolha, BARATO).unwrap();
    let mais_caro = passo.mais_uma(Papel::Escolha, CARO);
    assert!(matches!(
        mais_caro,
        Err(Erro::ModeloCaro { percentual: 100 })
    ));
    drop(passo);

    let recusa = cena.recusa(Papel::Plano, BARATO);
    assert!(matches!(
        recusa,
        Erro::LimiteAtingido {
            percentual: 100,
            ..
        }
    ));
    let texto = recusa.com_o_que_falta(&["salvar a planilha", "fechar o Excel"]);
    assert_eq!(
        texto,
        format!("{recusa} Ficou por fazer: salvar a planilha; fechar o Excel.")
    );
    assert_eq!(recusa.com_o_que_falta(&[]), recusa.to_string());
}

#[test]
fn avisa_uma_vez_em_70_por_cento() {
    let cena = Cena::com_limite(100 * DOLAR, 70 * DOLAR - 1);
    assert_eq!(cena.gasto.aviso().unwrap(), None);
    // O que está só reservado ainda não conta para o aviso.
    let passo = cena.passo(Papel::Plano, BARATO);
    assert_eq!(cena.gasto.aviso().unwrap(), None);
    passo.medidor()(medida(BARATO, 1));
    drop(passo);
    assert_eq!(
        cena.gasto.aviso().unwrap().as_deref(),
        Some(
            "Você já usou 70% do limite de US$ 100,00 deste mês. Em 90%, troco o modelo de IA mais caro por um mais barato, se houver. Em 100%, só faço o que não precisa da IA."
        )
    );
    assert_eq!(cena.gasto.aviso().unwrap(), None);

    // Nem depois de abrir o app de novo.
    let Cena { gasto, dia, pasta } = cena;
    drop(gasto);
    let gasto = abrir_no_dia(&pasta, &dia);
    assert_eq!(gasto.aviso().unwrap(), None);

    // Um limite novo e um mês novo têm o próprio aviso.
    gasto.definir_limite(80 * DOLAR, 1).unwrap();
    assert!(gasto.aviso().unwrap().unwrap().contains("87%"));
    *dia.lock().unwrap() = "2027-01-01".into();
    assert_eq!(gasto.aviso().unwrap(), None);
    let passo = gasto.comecar_passo(Papel::Plano, BARATO).unwrap();
    passo.medidor()(medida(BARATO, 60 * DOLAR));
    assert!(gasto.aviso().unwrap().unwrap().contains("75%"));
}

/// O mês com US$ 60 em cada provedor, em dias diferentes, metade como estimativa.
fn mes_espalhado() -> Cena {
    let cena = Cena::nova();
    let estimar = |modelo, entrada| {
        let passo = cena.passo(Papel::Plano, modelo);
        let interrompida = uso(
            modelo,
            Papel::Plano,
            Desfecho::Cancelada,
            tokens(entrada, 0),
            None,
        );
        passo.medidor()(interrompida);
    };
    cena.mudar_dia("2026-12-10");
    // 4.000 tokens de saída supostos completam os US$ 30.
    estimar(CARO, (30 * DOLAR - 4_000 * 10_000) / 2_000);
    cena.gastar(CARO, 30 * DOLAR);
    cena.mudar_dia("2026-12-11");
    estimar(BARATO, (30 * DOLAR - 4_000 * 2_500) / 500);
    cena.gastar(BARATO, 30 * DOLAR);
    cena.mudar_dia("2026-12-22");
    assert_eq!(cena.resumo().total.hoje, parcela(0, 0));
    assert_eq!(cena.resumo().total.mes, parcela(120 * DOLAR, 60 * DOLAR));
    cena
}

#[test]
fn o_limite_e_o_aviso_contam_o_mes_todo_com_estimativa_e_todos_os_provedores() {
    let cena = mes_espalhado();
    let limite = 120 * DOLAR;
    cena.gasto.definir_limite(limite, 1).unwrap();
    let recusa = cena.recusa(Papel::Escolha, BARATO);
    assert!(matches!(
        recusa,
        Erro::LimiteAtingido {
            percentual: 100,
            ..
        }
    ));
    assert!(
        cena.resumo()
            .texto()
            .contains("Gasto do mês: US$ 120,00, 100% do limite")
    );
    // Sem uma das partes, o gasto ficaria abaixo dos 70%.
    cena.gasto.definir_limite(170 * DOLAR, 1).unwrap();
    assert!(cena.gasto.aviso().unwrap().unwrap().contains("70%"));
    // E abaixo dos 90%.
    cena.gasto.definir_limite(133 * DOLAR, 1).unwrap();
    let recusa = cena.recusa(Papel::Plano, CARO);
    assert!(matches!(recusa, Erro::ModeloCaro { percentual: 90 }));
}

#[test]
fn passos_caros_ao_mesmo_tempo_nao_passam_juntos_dos_90_por_cento() {
    let cena = Cena::com_limite(10 * PLANO_CARO, 0);
    // O nono chegaria aos 90%.
    let abertos: Vec<_> = (0..8).map(|_| cena.passo(Papel::Plano, CARO)).collect();
    let recusa = cena.recusa(Papel::Plano, CARO);
    assert!(matches!(recusa, Erro::ModeloCaro { percentual: 0 }));
    let recusa = abertos[0].mais_uma(Papel::Plano, CARO);
    assert!(matches!(recusa, Err(Erro::ModeloCaro { percentual: 0 })));
    drop(cena.passo(Papel::Plano, BARATO));
}

#[test]
fn com_o_limite_esgotado_o_modelo_caro_tambem_ouve_como_aumentar() {
    for gasto in [100 * DOLAR, 105 * DOLAR] {
        let cena = Cena::com_limite(100 * DOLAR, gasto);
        let recusa = cena.recusa(Papel::Plano, CARO);
        assert!(matches!(recusa, Erro::LimiteAtingido { .. }));
        assert!(recusa.to_string().contains("aumente o limite"));
    }
    // Falta pouco para acabar, mas um modelo mais barato ainda cabe.
    let cena = Cena::com_limite(100 * DOLAR, 100 * DOLAR - PLANO_BARATO);
    assert!(matches!(
        cena.recusa(Papel::Plano, CARO),
        Erro::ModeloCaro { .. }
    ));
    // Com o resto já reservado por outro passo, não cabe.
    let _aberto = cena.passo(Papel::Plano, BARATO);
    assert!(matches!(
        cena.recusa(Papel::Plano, CARO),
        Erro::LimiteAtingido { .. }
    ));
}

#[test]
fn o_aviso_diz_o_que_ja_mudou() {
    for (gasto, texto) in [
        (
            89,
            "Você já usou 89% do limite de US$ 100,00 deste mês. Em 90%, troco o modelo de IA mais caro por um mais barato, se houver. Em 100%, só faço o que não precisa da IA.",
        ),
        (
            90,
            "Você já usou 90% do limite de US$ 100,00 deste mês. Daqui até 100%, uso só os modelos de IA mais baratos, se houver. Depois, só faço o que não precisa da IA.",
        ),
        (
            99,
            "Você já usou 99% do limite de US$ 100,00 deste mês. Daqui até 100%, uso só os modelos de IA mais baratos, se houver. Depois, só faço o que não precisa da IA.",
        ),
        (
            100,
            "Você já usou 100% do limite de US$ 100,00 deste mês. Até o mês virar, só faço o que não precisa da IA, como abrir um app. Para continuar agora, aumente o limite nas configurações de gasto.",
        ),
        (
            130,
            "Você já usou 130% do limite de US$ 100,00 deste mês. Até o mês virar, só faço o que não precisa da IA, como abrir um app. Para continuar agora, aumente o limite nas configurações de gasto.",
        ),
    ] {
        let cena = Cena::com_limite(100 * DOLAR, gasto * DOLAR);
        assert_eq!(cena.gasto.aviso().unwrap().as_deref(), Some(texto));
    }
}

#[test]
fn avisos_pedidos_ao_mesmo_tempo_saem_uma_vez() {
    let cena = Cena::com_limite(100 * DOLAR, 80 * DOLAR);
    for _ in 0..LARGADAS {
        // O limite escolhido de novo libera outro aviso.
        cena.gasto.definir_limite(100 * DOLAR, 1).unwrap();
        let avisos = ao_mesmo_tempo(|| cena.gasto.aviso().unwrap());
        assert_eq!(avisos.iter().flatten().count(), 1);
    }
}

#[test]
fn sem_gravar_o_limite_e_o_aviso_dao_erro() {
    let cena = Cena::com_limite(100 * DOLAR, 80 * DOLAR);
    disco_falha(&cena.gasto, true);
    let novo = cena.gasto.definir_limite(200 * DOLAR, 1);
    assert!(matches!(novo, Err(Erro::Banco(_))));
    assert!(matches!(cena.gasto.aviso(), Err(Erro::Banco(_))));
    // O limite antigo continua valendo, e o aviso sai quando o disco volta.
    disco_falha(&cena.gasto, false);
    assert_eq!(cena.resumo().limite, Some(100 * DOLAR));
    assert!(cena.gasto.aviso().unwrap().is_some());
}

#[test]
fn gasto_que_o_disco_nao_aceitou_conta_no_limite() {
    let cena = Cena::com_limite(100 * DOLAR, 0);
    let passo = cena.passo(Papel::Plano, BARATO);
    disco_falha(&cena.gasto, true);
    passo.medidor()(medida(BARATO, 100 * DOLAR));
    let recusa = cena.recusa(Papel::Plano, BARATO);
    assert!(matches!(
        recusa,
        Erro::LimiteAtingido {
            percentual: 100,
            ..
        }
    ));
}

#[test]
fn o_mes_vira_na_renovacao_escolhida() {
    let pasta = Pasta::nova();
    let mut livro = Livro::abrir(&pasta.0, PASSOS).unwrap();
    for (renovacao, hoje, inicio) in [
        (1, "2026-12-01", "2026-12-01"),
        (1, "2026-12-31", "2026-12-01"),
        (15, "2026-12-14", "2026-11-15"),
        (15, "2026-12-15", "2026-12-15"),
        (15, "2027-01-03", "2026-12-15"),
        (31, "2027-02-27", "2027-01-31"),
        (31, "2027-02-28", "2027-02-28"),
        (31, "2027-03-30", "2027-02-28"),
        (31, "2027-04-30", "2027-04-30"),
        (30, "2028-02-28", "2028-01-30"),
        (30, "2028-02-29", "2028-02-29"),
    ] {
        livro.definir_limite(DOLAR, renovacao).unwrap();
        let mes = livro.mes(hoje).unwrap();
        assert_eq!(mes.inicio, inicio, "dia {renovacao}, em {hoje}");
    }
}

#[test]
fn a_renovacao_libera_o_limite() {
    let cena = Cena::nova();
    cena.gasto.definir_limite(2 * PLANO_BARATO, 23).unwrap();
    let antigo = cena.passo(Papel::Plano, BARATO);
    cena.gastar(BARATO, PLANO_BARATO);
    cena.recusa(Papel::Plano, BARATO);
    // A reserva e o gasto do passo que começou antes ficam no mês anterior, que está cheio.
    cena.mudar_dia("2026-12-23");
    let novos = [(); 2].map(|()| cena.passo(Papel::Plano, BARATO));
    cena.recusa(Papel::Plano, BARATO);
    drop(novos);
    let mais_caro = antigo.mais_uma(Papel::Escolha, CARO);
    assert!(matches!(
        mais_caro,
        Err(Erro::ModeloCaro { percentual: 50 })
    ));
    antigo.medidor()(medida(BARATO, PLANO_BARATO));
    assert_eq!(cena.resumo().total.mes, parcela(0, 0));
}

#[test]
fn limite_sobrevive_ao_reinicio_e_a_troca_de_versao() {
    let pasta = Pasta::nova();
    let antigo = Livro::abrir(&pasta.0, &PASSOS[..1]).unwrap();
    let sql = "INSERT INTO gastos VALUES ('2026-12-10', 'um', 0, 40)";
    antigo.conexao.execute_batch(sql).unwrap();
    drop(antigo);
    let dia = Dia::new(Mutex::new("2026-12-22".into()));
    let gasto = abrir_no_dia(&pasta, &dia);
    assert_eq!(gasto.resumo().unwrap().total.mes, parcela(40, 0));
    gasto.definir_limite(7 * DOLAR, 15).unwrap();
    drop(gasto);
    let resumo = abrir_no_dia(&pasta, &dia).resumo().unwrap();
    assert_eq!(resumo.limite, Some(7 * DOLAR));
    assert_eq!(resumo.total.mes, parcela(0, 0), "a renovação é no dia 15");
}

#[test]
fn o_resumo_fala_em_dinheiro_e_porcentagem() {
    let cena = Cena::com_limite(200 * DOLAR, 0);
    assert_eq!(
        cena.resumo().texto(),
        "Gasto de hoje: US$ 0,00. Gasto do mês: US$ 0,00, 0% do limite de US$ 200,00."
    );
    let passo = cena.passo(Papel::Plano, BARATO);
    let nada = Tokens::default();
    passo.medidor()(uso(BARATO, Papel::Plano, Desfecho::Cancelada, nada, None));
    cena.mudar_dia("2026-12-23");
    cena.gastar(BARATO, 12_345_000_000);
    assert_eq!(
        cena.resumo().texto(),
        "Gasto de hoje: US$ 12,35. Gasto do mês: US$ 12,35, 6% do limite de US$ 200,00. Do gasto do mês, menos de US$ 0,01 é estimativa."
    );
    cena.gastar(CARO, 10_000_000 - 1);
    assert_eq!(cena.resumo().provedores["dois"].hoje.total, 9_999_999);
    cena.gastar(BARATO, 1_188_655_001);
    assert_eq!(cena.resumo().total.hoje.total, 13_543_655_000);

    let sem_limite = Resumo {
        limite: None,
        ..cena.resumo()
    };
    assert_eq!(
        sem_limite.texto(),
        "Gasto de hoje: US$ 13,54. Gasto do mês: US$ 13,55. Do gasto do mês, menos de US$ 0,01 é estimativa."
    );
}

#[test]
fn dinheiro_arredonda_no_centavo() {
    for (valor, texto) in [
        (0, "US$ 0,00"),
        (1, "menos de US$ 0,01"),
        (9_999_999, "menos de US$ 0,01"),
        (10_000_000, "US$ 0,01"),
        (14_999_999, "US$ 0,01"),
        (15_000_000, "US$ 0,02"),
        (1_050_000_000, "US$ 1,05"),
    ] {
        assert_eq!(dinheiro(valor), texto);
    }
}

#[test]
fn nenhum_texto_fala_em_token() {
    let limite = DOLAR;
    let percentual = 90;
    let recusas = [
        Erro::SemLimite,
        Erro::LimiteAtingido { percentual, limite },
        Erro::ModeloCaro { percentual },
        Erro::AjusteInvalido,
        Erro::SemPreco,
        Erro::VersaoMaisNova,
    ];
    for texto in recusas.map(|recusa| recusa.to_string()) {
        assert!(!texto.to_lowercase().contains("token"), "{texto}");
    }
}

// Com a interface de verdade

/// Um provedor sem rede, que responde na hora. A escolha sempre falha.
struct Inventado(Falha);

struct UmaLinha(Option<String>);

impl Fluxo for UmaLinha {
    fn proximo<'a>(&'a mut self, medicao: &'a mut Medicao) -> Futuro<'a, Option<String>> {
        medicao.tokens = tokens(10, 20);
        let linha = self.0.take();
        Box::pin(async { Ok(linha) })
    }
}

impl Provedor for Inventado {
    fn nome(&self) -> &'static str {
        "um"
    }

    fn ficha(&self, _: &str) -> Option<Ficha> {
        Some(Ficha {
            desliga_raciocinio: true,
            preco: PRECO_BARATO,
        })
    }

    fn preparar(&self) -> Futuro<'_, ()> {
        Box::pin(async { Ok(()) })
    }

    fn planejar<'a>(&'a self, _: &'a str, _: &'a Pedido) -> Futuro<'a, Box<dyn Fluxo>> {
        Box::pin(async { Ok(Box::new(UmaLinha(Some("abrir\n".into()))) as Box<dyn Fluxo>) })
    }

    fn escolher<'a>(
        &'a self,
        _: &'a str,
        _: &'a Pergunta,
        _: &'a mut Medicao,
    ) -> Futuro<'a, Escolha> {
        Box::pin(async { Err(self.0) })
    }
}

/// O provedor responde na hora, então uma volta basta.
fn esperar<T>(futuro: impl Future<Output = T>) -> T {
    match pin!(futuro).poll(&mut Context::from_waker(Waker::noop())) {
        Poll::Ready(valor) => valor,
        Poll::Pending => panic!("o provedor de teste não espera"),
    }
}

fn ligar(passo: &Passo, falha: Falha) -> Modelos {
    let escolhido = ModeloEscolhido {
        provedor: "um".into(),
        modelo: BARATO.into(),
    };
    let configuracao = Configuracao {
        plano: escolhido.clone(),
        escolha: escolhido,
    };
    Modelos::ligar(configuracao, &[Arc::new(Inventado(falha))], passo.medidor()).unwrap()
}

fn pedido_vazio() -> Pedido {
    Pedido {
        instrucoes: String::new(),
        conteudo: String::new(),
        raciocinio: Raciocinio::Desligado,
    }
}

fn pergunta() -> Pergunta {
    Pergunta {
        pedido: pedido_vazio(),
        opcoes: vec!["a".into(), "b".into()],
    }
}

#[test]
fn o_medidor_do_passo_serve_aos_modelos() {
    let cena = Cena::nova();
    let passo = cena.passo(Papel::Plano, BARATO);
    let ligados = ligar(&passo, Falha::SemRede);

    let mut plano = esperar(ligados.planejar(&pedido_vazio())).unwrap();
    while let Some(linha) = esperar(plano.proxima_linha()) {
        assert_eq!(linha.unwrap(), "abrir");
    }
    let custo = 10 * 100 + 20 * 500;
    assert_eq!(cena.resumo().total.mes, parcela(custo, 0));

    passo.mais_uma(Papel::Plano, BARATO).unwrap();
    drop(esperar(ligados.planejar(&pedido_vazio())).unwrap());
    let mut total = parcela(custo + PLANO_BARATO, PLANO_BARATO);
    assert_eq!(cena.resumo().total.mes, total);

    passo.mais_uma(Papel::Escolha, BARATO).unwrap();
    assert!(esperar(ligados.escolher(&pergunta())).is_err());
    total = parcela(
        total.total + ESCOLHA_BARATA,
        total.estimado + ESCOLHA_BARATA,
    );
    assert_eq!(cena.resumo().total.mes, total);
    // As três chamadas foram medidas: não sobra reserva.
    assert_eq!(cena.depois_da_queda().total.mes, total);
}

#[test]
#[ignore = "mede o disco"]
fn tempo_de_um_passo() {
    let cena = Cena::nova();
    let inicio = Instant::now();
    for _ in 0..200 {
        cena.gastar(BARATO, 1);
    }
    println!("por passo: {:?}", inicio.elapsed() / 200);
}

#[test]
fn cem_tentativas_sem_internet_nao_mudam_o_gasto() {
    let cena = Cena::com_limite(20 * DOLAR, 15 * DOLAR);
    let antes = cena.resumo();
    for _ in 0..100 {
        let passo = cena.passo(Papel::Escolha, BARATO);
        let ligados = ligar(&passo, Falha::SemConexao);
        assert!(esperar(ligados.escolher(&pergunta())).is_err());
    }
    assert_eq!(cena.resumo(), antes);
    // A reserva some na hora da falha, com o passo ainda aberto.
    let passo = cena.passo(Papel::Escolha, BARATO);
    assert_ne!(cena.depois_da_queda().total, antes.total);
    let ligados = ligar(&passo, Falha::SemConexao);
    assert!(esperar(ligados.escolher(&pergunta())).is_err());
    assert_eq!(cena.depois_da_queda(), antes);
}
