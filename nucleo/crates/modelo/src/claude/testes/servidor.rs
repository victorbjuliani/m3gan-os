//! Um servidor HTTP falso, só com a biblioteca padrão. Atende uma conexão por thread e
//! entrega as respostas na ordem em que foram dadas.

use std::collections::VecDeque;
use std::io::{BufRead, BufReader, Read, Write};
use std::net::{TcpListener, TcpStream};
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use serde_json::Value;

#[derive(Clone, Copy)]
pub enum Fim {
    /// A resposta termina, e a conexão continua aberta.
    Completa,
    /// A conexão cai antes de a resposta terminar.
    Derruba,
    /// Fica em silêncio até o outro lado fechar.
    Segura,
}

pub struct Resposta {
    /// Zero não manda nem o cabeçalho.
    pub status: u16,
    pub cabecalho: String,
    pub pedacos: Vec<Vec<u8>>,
    pub pausa: Duration,
    pub fim: Fim,
}

impl Resposta {
    pub fn ok(corpo: Vec<u8>) -> Self {
        Self {
            status: 200,
            cabecalho: String::new(),
            pedacos: vec![corpo],
            pausa: Duration::ZERO,
            fim: Fim::Completa,
        }
    }
}

pub struct Recebido {
    /// Primeira linha e cabeçalhos, em minúsculas.
    pub cabecalho: String,
    pub corpo: Value,
}

pub struct Servidor {
    pub endereco: String,
    conexoes: Arc<AtomicUsize>,
    recebidos: Receiver<Recebido>,
    fechados: Receiver<()>,
    desligado: Arc<AtomicBool>,
}

struct Atendimento {
    respostas: Mutex<VecDeque<Resposta>>,
    recebidos: Sender<Recebido>,
    fechados: Sender<()>,
}

impl Servidor {
    pub fn novo(respostas: impl IntoIterator<Item = Resposta>) -> Self {
        let escuta = TcpListener::bind("127.0.0.1:0").unwrap();
        let endereco = format!("http://{}", escuta.local_addr().unwrap());
        let (recebidos_, recebidos) = channel();
        let (fechados_, fechados) = channel();
        let atendimento = Arc::new(Atendimento {
            respostas: Mutex::new(respostas.into_iter().collect()),
            recebidos: recebidos_,
            fechados: fechados_,
        });
        let conexoes = Arc::new(AtomicUsize::new(0));
        let desligado = Arc::new(AtomicBool::new(false));
        let (contador, parar) = (conexoes.clone(), desligado.clone());
        std::thread::spawn(move || {
            for conexao in escuta.incoming() {
                if parar.load(Ordering::SeqCst) {
                    return;
                }
                contador.fetch_add(1, Ordering::SeqCst);
                let atendimento = atendimento.clone();
                std::thread::spawn(move || atender(conexao.unwrap(), &atendimento));
            }
        });
        Self {
            endereco,
            conexoes,
            recebidos,
            fechados,
            desligado,
        }
    }

    pub fn conexoes(&self) -> usize {
        self.conexoes.load(Ordering::SeqCst)
    }

    pub fn recebido(&self) -> Recebido {
        self.recebidos.recv_timeout(Duration::from_secs(5)).unwrap()
    }

    pub fn esperar_fechar(&self, limite: Duration) {
        self.fechados
            .recv_timeout(limite)
            .expect("o pedido continuou aberto");
    }

    /// Fecha a porta. As próximas conexões são recusadas.
    pub fn desligar(&self) {
        self.desligado.store(true, Ordering::SeqCst);
        let porta = self.endereco.trim_start_matches("http://");
        drop(TcpStream::connect(porta));
        while TcpStream::connect(porta).is_ok() {}
    }
}

fn atender(conexao: TcpStream, atendimento: &Atendimento) -> Option<()> {
    conexao.set_nodelay(true).ok()?;
    let mut leitura = BufReader::new(conexao.try_clone().ok()?);
    let mut escrita = conexao;
    loop {
        let recebido = receber(&mut leitura)?;
        let _ = atendimento.recebidos.send(recebido);
        let resposta = atendimento.respostas.lock().unwrap().pop_front()?;
        if resposta.status > 0 {
            let Resposta {
                status, cabecalho, ..
            } = &resposta;
            write!(
                escrita,
                "HTTP/1.1 {status} X\r\n{cabecalho}transfer-encoding: chunked\r\n\r\n"
            )
            .ok()?;
        }
        for (posicao, pedaco) in resposta.pedacos.iter().enumerate() {
            if posicao > 0 {
                std::thread::sleep(resposta.pausa);
            }
            if !pedaco.is_empty() {
                write!(escrita, "{:x}\r\n", pedaco.len()).ok()?;
                escrita.write_all(pedaco).ok()?;
                escrita.write_all(b"\r\n").ok()?;
            }
        }
        match resposta.fim {
            Fim::Completa => escrita.write_all(b"0\r\n\r\n").ok()?,
            Fim::Derruba => return None,
            Fim::Segura => {
                // Acaba quando o outro lado fecha, com ou sem aviso.
                let _ = leitura.read(&mut [0]);
                let _ = atendimento.fechados.send(());
                return None;
            }
        }
    }
}

fn receber(leitura: &mut BufReader<TcpStream>) -> Option<Recebido> {
    let mut cabecalho = String::new();
    while !cabecalho.ends_with("\r\n\r\n") {
        if leitura.read_line(&mut cabecalho).ok()? == 0 {
            return None;
        }
    }
    let cabecalho = cabecalho.to_lowercase();
    let tamanho = cabecalho
        .split_once("content-length: ")
        .map_or(0, |(_, resto)| {
            resto.lines().next().unwrap().parse().unwrap()
        });
    let mut corpo = vec![0; tamanho];
    leitura.read_exact(&mut corpo).ok()?;
    let corpo = serde_json::from_slice(&corpo).unwrap_or_default();
    Some(Recebido { cabecalho, corpo })
}
