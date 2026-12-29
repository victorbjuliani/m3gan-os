//! Decide o que da tela e do pedido vai ao modelo.
//!
//! Nenhuma regra de texto sabe que "margarida" é uma senha. O macOS sabe se um item é botão, campo
//! ou texto, e é isso que conta: numa janela que fala de senha, só vão os nomes de botões, links,
//! menus, campos e outros controles. O título não vai. Uma imagem levaria o texto que saiu daqui, e por
//! isso não pode ir com a regra ligada.
//!
//! Continua passando o segredo numa janela que não fala dele, ou que seja o nome de um botão, de
//! um link ou de outro controle.

use std::collections::{HashMap, HashSet};
use std::hash::{BuildHasher, RandomState};
use std::ops::Range;

use interacoes::{
    cita_segredo, fala_de_frase, fala_de_segredo, formatos, rotula_segredo, segredos, trocar,
};
use plano::{Antigo, AppAberto, Decisor, Elemento, Origem, Proposta, Risco, SemAvaliacao};
use risco::Regras;

use crate::tarefa::Tela;

/// O número vem colado: separado, "oculto" contaria como uma palavra que apareceu na tela.
const MARCA: &str = "[oculto";

/// Os papéis em que o nome é da interface, separados por `|`, como as outras listas.
const COM_NOME: &str = "botão|item de menu|link|aba|caixa de seleção|opção|controle deslizante";
/// Os papéis em que o nome é o conteúdo e o detalhe é o rótulo. Nos outros, tudo é conteúdo.
const COM_CONTEUDO: &str = "campo|lista";

/// Onde cada mensagem pode contar separada.
const CORREIOS: &str = "com.apple.mail|com.microsoft.outlook";
/// Pedaços do nome ou da identidade de quem guarda senhas.
const COFRES: &str = "1password|agilebits|acesso às chaves|bitwarden|dashlane|enpass|keepass|\
    keeper password|keychain|lastpass|macpass|nordpass|passwords|proton pass|roboform|senhas|\
    strongbox";

fn esta_em(um: &str, lista: &str) -> bool {
    lista.split('|').any(|outro| outro == um)
}

/// Em bytes, para os nomes e, à parte, para o conteúdo, que acima dele não vai.
/// Também é o máximo de conteúdo de campos que se procura no resto da tela.
const TETO: usize = 64 * 1024;
/// Quantas palavras seguidas a procura do conteúdo de um campo compara.
const SEGUIDAS: usize = 32;

const COFRE: &str = "Parei porque este app guarda senhas, e eu não leio a janela dele. Faça esta \
    parte você.";
const FRASE: &str = "Parei porque esta janela fala de uma frase de recuperação, e ela não vai para \
    o modelo de IA. Faça esta parte você.";
const DEMAIS: &str = "Parei porque esta janela tem botões e campos demais para eu conferir com \
    segurança. Faça esta parte você.";
const JANELA: &str = "Esta janela fala de senha ou código, então não li o texto dela.";
const MENSAGEM: &str = "Uma mensagem fala de senha ou código, então não li o texto dela.";
const GRANDE: &str = "Esta janela tem texto demais, então só li os nomes de botões e campos.";
const INCOMPLETA: &str = "Não consegui ler esta janela até o fim, então não enviei o texto dela.";

/// Cada texto escondido tem um número, que não muda durante a tarefa. Sem ele, duas telas que só
/// diferem no segredo pareceriam a mesma, e o sim dado a uma valeria para a outra. O original não
/// é guardado, só um resumo dele que muda a cada tarefa.
#[derive(Default)]
pub(crate) struct Mascara {
    resumo: RandomState,
    numeros: HashMap<u64, usize>,
    /// Cada leitura em que uma janela, ou uma mensagem dela, falou de segredo. Só a janela (`true`)
    /// conta como quem fala até o fim da tarefa.
    falaram: Vec<(Origem, bool)>,
    /// O que os campos desta tarefa já esconderam por ser segredo, em qualquer leitura.
    dos_campos: DosCampos,
    /// O resumo de cada palavra que saiu de uma intenção porque a janela dela passou a falar.
    das_intencoes: HashSet<u64>,
    /// O resumo de cada palavra deles, e de cada duas seguidas. Só vale ao lado de uma marca.
    pares: HashSet<u64>,
    /// O que os campos da última leitura escondem só porque ela veio cortada ou grande.
    da_leitura: DosCampos,
    /// Os textos grandes da última leitura e se cada um fala. Examinar de novo levaria tempo.
    grandes: HashMap<u64, usize>,
    /// A última leitura, também se foi recusada.
    pub esta: Origem,
}

impl Mascara {
    /// Vazio se o pedido não pode ir. "Revisa o código da PR" vai: numa tela, ficaria a dúvida.
    pub fn pedido(&mut self, pedido: &str) -> Option<String> {
        fora_da_tela();
        let trechos = segredos(pedido);
        let fala = cita_segredo(pedido) || fala_de_frase(pedido);
        let vai = !fala && trechos.first() != Some(&(0..pedido.len()));
        vai.then(|| self.esconder(pedido, trechos))
    }

    /// O que vai ao modelo e o que dizer à pessoa sobre o que não foi lido. Se nada pode ir, a
    /// falha diz por quê.
    pub fn tela(
        &mut self,
        lida: Tela,
    ) -> Result<(plano::Tela, Option<&'static str>), &'static str> {
        fora_da_tela();
        self.esta = Origem {
            app: lida.app.clone(),
            identidade: lida.identidade.clone().filter(|um| !um.trim().is_empty()),
            titulo: self.resumo.hash_one(&lida.janela),
            leitura: self.esta.leitura + 1,
            escondida: false,
        };
        let app = lida.app.to_lowercase();
        let identidade = lida.identidade.as_deref().unwrap_or_default();
        let identidade = identidade.trim().to_lowercase();
        let quem = format!("{app}\n{identidade}").replace("a\u{300}", "à");
        if COFRES.split('|').any(|cofre| quem.contains(cofre)) {
            return Err(COFRE);
        }

        // O título de uma mensagem aberta é o assunto dela, e aí a janela toda conta junto.
        let titulo_fala = fala_de_segredo(&lida.janela);
        let separa = esta_em(&identidade, CORREIOS) && !titulo_fala;
        // A parte 0 é a janela, e cada uma das outras é uma mensagem.
        let mut textos = vec![lida.texto];
        let mut partes: HashMap<u32, Vec<usize>> = HashMap::new();
        for mensagem in lida.mensagens {
            if !separa {
                textos[0] += "\n";
                textos[0] += &mensagem.texto;
                continue;
            }
            for numero in mensagem.elementos {
                partes.entry(numero).or_default().push(textos.len());
            }
            textos.push(mensagem.texto);
        }
        let partes_de = |um: &Elemento| partes.get(&um.numero).map_or(&[0][..], Vec::as_slice);

        let mut elementos = lida.elementos;
        let (mut nomes, mut conteudo) = (lida.janela.len(), textos.iter().map(String::len).sum());
        for um in &elementos {
            let detalhe = um.detalhe.as_ref().map_or(0, String::len);
            nomes += um.papel.len() + detalhe;
            *(if com_nome(um) {
                &mut nomes
            } else {
                &mut conteudo
            }) += um.nome.len();
        }
        let grande = conteudo > TETO;
        // Só vale nesta leitura. A seguinte, inteira, volta a mostrar o texto.
        let sem_texto = grande || lida.incompleta;

        let mut falam = vec![false; textos.len()];
        falam[0] = titulo_fala;
        let mut com_frase = vec![false; textos.len()];
        com_frase[0] = fala_de_frase(&lida.janela);
        let mut conferir = |partes: &[usize], texto: &str| {
            let (frase, fala) = (fala_de_frase(texto), fala_de_segredo(texto));
            for parte in partes {
                falam[*parte] |= fala || frase;
                com_frase[*parte] |= frase;
            }
        };
        for (parte, texto) in textos.iter().enumerate().filter(|_| !grande) {
            conferir(&[parte], texto);
        }
        for um in &elementos {
            let nome = (com_nome(um) || !grande).then_some(&um.nome);
            for campo in nome.into_iter().chain([&um.papel]).chain(&um.detalhe) {
                conferir(partes_de(um), campo);
            }
        }
        // De um texto grande só se quer saber se ele fala. Ele já não vai, e a tela de agora não muda.
        let mut vistos = HashMap::new();
        let mut fala = |texto: &String| {
            let qual = self.resumo.hash_one(texto);
            let examinar = || usize::from(fala_de_frase(texto) || fala_de_segredo(texto));
            let fala = self.grandes.get(&qual).copied().unwrap_or_else(examinar);
            vistos.insert(qual, fala);
            fala > 0
        };
        let mut no_grande = vec![false; textos.len()];
        for (parte, texto) in textos.iter().enumerate().filter(|_| grande) {
            no_grande[parte] = fala(texto);
        }
        for um in elementos.iter().filter(|um| grande && !com_nome(um)) {
            let fala = fala(&um.nome);
            for parte in partes_de(um) {
                no_grande[*parte] |= fala;
            }
        }
        self.grandes = vistos;
        // Uma mensagem com a frase some inteira.
        let recusa = (nomes > TETO).then_some(DEMAIS);
        let recusa = recusa.or(com_frase[0].then_some(FRASE));
        let mut janelas = self.falaram.iter().filter(|(_, janela)| *janela);
        let desde = janelas.find_map(|(um, _)| um.mesma_janela(&self.esta).then_some(um.leitura));
        if no_grande.contains(&true) || falam.contains(&true) {
            let janela = falam[0] && recusa.is_none();
            self.falaram.push((self.esta.clone(), janela));
        }
        if let Some(leitura) = desde.filter(|_| recusa.is_none()) {
            // O app pode vir depois com a identidade, ou com outro nome.
            let esta = self.esta.clone();
            self.falaram.push((Origem { leitura, ..esta }, true));
        }
        falam[0] |= desde.is_some();
        self.esta.escondida = (falam[0] || no_grande[0]) && !separa;
        let ligada = |um: &Elemento| {
            let mut dele = partes_de(um).iter();
            dele.find(|parte| sem_texto || falam[**parte]).copied()
        };

        let campos = elementos.iter().filter_map(|um| {
            // Os de senha primeiro, e depois os outros que podem ser: o resto pode encher o espaço.
            let ordem = match () {
                _ if com_nome(um) => return None,
                _ if um.detalhe.as_deref().is_some_and(fala_de_segredo) => 0,
                _ if rotulado(um) => 1,
                _ => 2,
            };
            let entra = ordem < 2 || com_conteudo(um) && ligada(um).is_some();
            entra.then_some((ordem, um))
        });
        let mut campos: Vec<_> = campos.collect();
        campos.sort_by_key(|(ordem, _)| *ordem);
        let mut do_campo = DosCampos::com(&self.resumo);
        let mut segredo = DosCampos::com(&self.resumo);
        for (ordem, um) in campos {
            do_campo.guardar(&um.nome, ordem < 2);
            let fala = |parte: &usize| falam[*parte] || no_grande[*parte];
            if ordem < 2 || partes_de(um).iter().any(fala) {
                segredo.guardar(&um.nome, ordem < 2);
                let baixo = um.nome.to_lowercase();
                let todas: Vec<_> = palavras(&baixo).map(|onde| &baixo[onde]).collect();
                let pares = todas.chunks(1).chain(todas.windows(2));
                // O que pode sobrar de uma palavra com número, ao lado da marca ou entre duas.
                let com_numero = todas.iter().filter(|uma| uma.contains(char::is_numeric));
                let restos = com_numero.flat_map(|uma| uma.split(char::is_numeric));
                let restos = restos.map(|resto| resto.to_owned() + "[");
                let todos = pares.map(|par| par.join(" ")).chain(restos);
                let todos = todos.map(|um| self.resumo.hash_one(um));
                self.pares.extend(todos);
            }
        }
        self.dos_campos.juntar(segredo);
        // Só aqui: numa prévia, a tarefa segue depois da recusa, e já sabe o que ela mostrou.
        recusa.map_or(Ok(()), Err)?;
        let mut escondeu = vec![false; textos.len()];
        for um in &mut elementos {
            let parte = ligada(um);
            // O assunto e o começo de uma mensagem podem ser o nome de um link.
            let da_mensagem = parte > Some(0) && um.papel != "botão";
            let (com_nome, rotulo) = (com_nome(um), com_conteudo(um));
            // O conteúdo dele não vai em janela nenhuma. Um botão "Copiar código" continua achável.
            let segredo = !com_nome && rotulado(um);
            let mut ver = |campo: &mut String, vai: bool, segredo: bool| {
                *campo = match parte {
                    Some(parte) if !vai => {
                        escondeu[parte] |= !campo.trim().is_empty();
                        self.tudo(campo)
                    }
                    None if segredo => self.tudo(campo),
                    _ => self.visivel(campo, parte.is_some(), &do_campo),
                }
            };
            ver(&mut um.nome, com_nome && !da_mensagem, segredo);
            ver(&mut um.papel, com_nome || rotulo, false);
            if let Some(detalhe) = &mut um.detalhe {
                ver(detalhe, rotulo, false);
            }
        }
        for (parte, texto) in textos.iter_mut().enumerate() {
            *texto = if sem_texto || falam[parte] {
                escondeu[parte] |= !texto.trim().is_empty();
                self.tudo(texto)
            } else {
                let linhas = texto.split_inclusive('\n');
                let linhas = linhas.map(|linha| self.visivel(linha, false, &do_campo));
                linhas.collect()
            };
        }
        // O título pode ser o assunto da mensagem que fala, ou o nome de um arquivo.
        let quem_fala = falam.iter().position(|fala| *fala);
        let janela = if sem_texto || quem_fala.is_some() {
            escondeu[quem_fala.unwrap_or(0)] |= !lida.janela.trim().is_empty();
            self.tudo(&lida.janela)
        } else {
            self.visivel(&lida.janela, false, &do_campo)
        };
        let aviso = match () {
            _ if grande => Some(GRANDE),
            _ if lida.incompleta => Some(INCOMPLETA),
            _ if escondeu[0] => Some(JANELA),
            _ => escondeu.contains(&true).then_some(MENSAGEM),
        };
        textos.retain(|texto| !texto.is_empty());
        let tela = plano::Tela {
            app: lida.app,
            identidade: lida.identidade,
            janela,
            elementos,
            texto: textos.join("\n"),
            incompleta: lida.incompleta,
        };
        do_campo.valores.retain(|_| sem_texto);
        self.da_leitura = do_campo;
        Ok((tela, aviso))
    }

    /// Um texto de uma tela anterior, sem o que se soube depois que é segredo: o que um campo
    /// escondeu e, se a janela dele passou a falar de segredo, o que ela mostrou, com o título.
    pub fn rever(&mut self, antigo: Antigo) -> String {
        let (texto, origem) = (antigo.texto, antigo.origem);
        let falou = self.falaram.iter().any(|(um, _)| {
            // Sem a identidade de uma delas, basta o título: o app pode ter vindo com outro nome.
            let falta = um.identidade.is_none() || origem.identidade.is_none();
            let mesma = um.mesma_janela(origem) || falta && um.titulo == origem.titulo;
            um.leitura > origem.leitura && mesma
        });
        let passou_a_falar = falou && !origem.escondida;
        if passou_a_falar && antigo.corte.is_some() {
            return self.tudo(texto);
        }
        // O que vem depois do corte só serve para reconhecer um segredo, e nunca vai.
        let letras = antigo.corte.unwrap_or(usize::MAX);
        let corte = texto.char_indices().nth(letras);
        let corte = corte.map_or(texto.len(), |(onde, _)| onde);
        let sobra = palavras(&texto[corte..]).nth(SEGUIDAS);
        let texto = sobra.map_or(texto, |onde| &texto[..corte + onde.start]);
        let mut trechos = self.dos_campos.repetidos(texto);
        trechos.extend(self.da_leitura.repetidos(texto));
        trechos.extend(self.ao_lado_das_marcas(texto));
        if passou_a_falar {
            // Uma marca de antes tem algarismo, e pareceria uma senha.
            let com_jeito = com_jeito_de_senha(texto).into_iter();
            for onde in com_jeito.filter(|onde| !tem_marca(&texto[onde.clone()])) {
                let formas = formas_de(&texto[onde.clone()], true);
                (self.das_intencoes).extend(formas.iter().map(|uma| self.resumo.hash_one(uma)));
                trechos.push(onde);
            }
        }
        // O modelo pode repetir uma delas numa intenção de outra janela, e escrevê-la lá.
        for uma in texto.split_whitespace() {
            let saiu = |uma: &String| self.das_intencoes.contains(&self.resumo.hash_one(uma));
            if formas_de(uma, false).iter().any(saiu) {
                let inicio = uma.as_ptr() as usize - texto.as_ptr() as usize;
                trechos.push(inicio..inicio + uma.len());
            }
        }
        trechos.retain(|onde| onde.start < corte);
        let fim = trechos.iter().fold(corte, |fim, onde| fim.max(onde.end));
        self.esconder(&texto[..fim], trechos)
    }

    /// Um texto antigo já veio com uma marca no lugar de cada número ou chave, e o campo que o repete
    /// não é igual a ele. Dos dois lados da marca, sai o que o campo tem na mesma ordem.
    fn ao_lado_das_marcas(&self, texto: &str) -> Vec<Range<usize>> {
        let todas: Vec<_> = palavras(texto).collect();
        let e_marca = |um: &Range<usize>| {
            texto[..um.start].ends_with('[') && texto[um.clone()].starts_with(&MARCA[1..])
        };
        let mut achados = Vec::new();
        for (marca, qual) in todas.iter().zip(0..).filter(|(um, _)| e_marca(um)) {
            for lado in [-1, 1] {
                let (mut trecho, mut antes) = (None::<Range<usize>>, String::new());
                for onde in (1..).map_while(|longe| todas.get((qual + lado * longe) as usize)) {
                    let nova = texto[onde.clone()].to_lowercase();
                    // O que está colado na marca é o resto de uma palavra que ela levou.
                    let colada = onde.end + 1 == marca.start || marca.end + 1 == onde.start;
                    let tem = |par: &str| self.pares.contains(&self.resumo.hash_one(par.trim()));
                    let mut restos = nova.split(char::is_numeric);
                    let sai = match lado {
                        _ if colada => restos.all(|resto| tem(&format!("{resto}["))),
                        1 => tem(&format!("{antes} {nova}")),
                        _ => tem(&format!("{nova} {antes}")),
                    };
                    if e_marca(onde) || !sai {
                        break;
                    }
                    antes = if colada { String::new() } else { nova };
                    let ja = trecho.unwrap_or(onde.clone());
                    trecho = Some(ja.start.min(onde.start)..ja.end.max(onde.end));
                }
                achados.extend(trecho);
            }
        }
        achados
    }

    /// O nome ou o texto que vai, sem os formatos conhecidos nem o que saiu de um campo. Com a
    /// regra ligada, sem as palavras com jeito de senha. Se disser qual é a senha, nada dele vai.
    fn visivel(&mut self, texto: &str, ligada: bool, do_campo: &DosCampos) -> String {
        if diz_o_segredo(texto) {
            return self.tudo(texto);
        }
        let mut trechos = formatos(texto);
        trechos.extend(do_campo.repetidos(texto));
        if ligada {
            trechos.extend(com_jeito_de_senha(texto));
        }
        self.esconder(texto, trechos)
    }

    fn tudo(&mut self, texto: &str) -> String {
        match texto.trim() {
            "" => texto.into(),
            _ => self.marca(texto),
        }
    }

    fn esconder(&mut self, texto: &str, mut trechos: Vec<Range<usize>>) -> String {
        trechos.sort_by_key(|onde| onde.start);
        trechos.dedup_by(|outro, um| {
            let juntos = outro.start < um.end;
            if juntos {
                um.end = um.end.max(outro.end);
            }
            juntos
        });
        trocar(texto, &trechos, |segredo| self.marca(segredo))
    }

    fn marca(&mut self, segredo: &str) -> String {
        // Um relógio que anda não muda a marca: pareceria um item novo, e a pessoa teria de
        // confirmar de novo.
        let segredo = &sem_hora(&segredo.split_whitespace().collect::<Vec<_>>().join(" "));
        let novo = self.numeros.len() + 1;
        let numero = self
            .numeros
            .entry(self.resumo.hash_one(segredo))
            .or_insert(novo);
        format!("{MARCA}{numero}]")
    }
}

/// O texto com "0:00" no lugar de cada hora, também colada a outro texto, como em "0:45/3:00".
fn sem_hora(texto: &str) -> String {
    // Ir letra a letra pesa num texto enorme.
    if !texto.contains(':') {
        return texto.into();
    }
    let da_hora = |letra: char| letra.is_ascii_digit() || letra == ':';
    let mut trocado = String::with_capacity(texto.len());
    for trecho in texto.split_inclusive(|letra| !da_hora(letra)) {
        let numero = trecho.trim_end_matches(|letra| !da_hora(letra));
        let hora = numero.trim_matches(':').contains(':');
        trocado.push_str(if hora { "0:00" } else { numero });
        trocado.push_str(&trecho[numero.len()..]);
    }
    trocado
}

fn com_nome(um: &Elemento) -> bool {
    esta_em(&um.papel, COM_NOME)
}

fn rotulado(um: &Elemento) -> bool {
    rotula_segredo(&um.papel) || um.detalhe.as_deref().is_some_and(rotula_segredo)
}

fn com_conteudo(um: &Elemento) -> bool {
    esta_em(&um.papel, COM_CONTEUDO)
}

/// Se há algo depois de "senha:" ou de "a senha é".
fn diz_o_segredo(texto: &str) -> bool {
    let texto = texto.replace("e\u{301}", "é");
    let separado = texto
        .replace(" é ", ":")
        .replace(" is ", ":")
        .replace('=', ":");
    let depois = separado.split_once(':').map_or("", |(_, depois)| depois);
    depois.contains(char::is_alphanumeric) && fala_de_segredo(&texto)
}

/// O que procurar no resto da tela: o conteúdo de cada campo escondido e, se o rótulo fala de
/// segredo, cada palavra dele. A busca junta no máximo [`SEGUIDAS`] palavras a partir de cada uma,
/// sejam quantos forem os campos.
#[derive(Default)]
struct DosCampos {
    /// O resumo de cada um, com um espaço depois de cada palavra.
    valores: HashSet<u64>,
    resumo: RandomState,
    maior: usize,
    guardado: usize,
}

impl DosCampos {
    fn com(resumo: &RandomState) -> Self {
        Self {
            resumo: resumo.clone(),
            ..Self::default()
        }
    }

    fn juntar(&mut self, outros: Self) {
        self.valores.extend(outros.valores);
        self.resumo = outros.resumo;
        self.maior = self.maior.max(outros.maior);
    }

    /// `cada_palavra` diz se uma palavra sozinha do conteúdo já pode ser o segredo.
    fn guardar(&mut self, conteudo: &str, cada_palavra: bool) {
        if self.guardado + conteudo.len() > TETO {
            return;
        }
        self.guardado += conteudo.len();
        let baixo = conteudo.to_lowercase();
        let todas: Vec<_> = palavras(&baixo).map(|onde| &baixo[onde]).collect();
        let sozinhas = todas.chunks(1).filter(|_| cada_palavra);
        // Um conteúdo comprido entra em pedaços que se cobrem, para nenhuma ponta ficar curta.
        for valor in sozinhas.chain(todas.windows(SEGUIDAS.min(todas.len()).max(1))) {
            // Até duas letras, apagaria nomes à toa.
            if valor.iter().map(|uma| uma.chars().count()).sum::<usize>() > 2 {
                self.maior = self.maior.max(valor.len());
                self.valores
                    .insert(self.resumo.hash_one(valor.join(" ") + " "));
            }
        }
    }

    /// Onde o texto repete um deles, sem ser parte de outra palavra. A caixa não conta.
    fn repetidos(&self, texto: &str) -> Vec<Range<usize>> {
        let todas: Vec<_> = palavras(texto).collect();
        let mut achados = Vec::new();
        for (qual, primeira) in todas.iter().enumerate() {
            let mut junto = String::new();
            for onde in todas[qual..].iter().take(self.maior) {
                junto += &texto[onde.clone()].to_lowercase();
                junto.push(' ');
                if self.valores.contains(&self.resumo.hash_one(&junto)) {
                    achados.push(primeira.start..onde.end);
                }
            }
        }
        achados
    }
}

/// Onde está cada palavra, sem os símbolos em volta.
fn palavras(texto: &str) -> impl Iterator<Item = Range<usize>> {
    let palavras = texto.split(|letra: char| !letra.is_alphanumeric());
    let palavras = palavras.filter(|uma| !uma.is_empty());
    palavras.map(|uma| {
        let inicio = uma.as_ptr() as usize - texto.as_ptr() as usize;
        inicio..inicio + uma.len()
    })
}

/// As palavras com algarismo ou símbolo, fora a pontuação das pontas, o hífen, a barra e o
/// apóstrofo.
fn com_jeito_de_senha(texto: &str) -> Vec<Range<usize>> {
    let de_palavra = |letra: char| letra.is_alphabetic() || "-/'’".contains(letra);
    let com_jeito = |uma: &&str| !miolo(uma).chars().all(de_palavra);
    let palavras = texto.split_whitespace().filter(com_jeito);
    let onde = |uma: &str| uma.as_ptr() as usize - texto.as_ptr() as usize;
    let onde = palavras.map(|uma| onde(uma)..onde(uma) + uma.len());
    onde.collect()
}

fn miolo(palavra: &str) -> &str {
    palavra.trim_matches(|letra: char| ".,:;!?…\"“”‘()[]*&+›»".contains(letra))
}

/// Como uma palavra que saiu pode se repetir: inteira ou um pedaço dela, sem os sinais das pontas. Para
/// `guardar`, sem palavra nem número comum, como "geral" de "#geral", fora o valor de um rótulo.
fn formas_de(palavra: &str, guardar: bool) -> Vec<String> {
    let corte = |letra: char| !letra.is_alphanumeric() && !"!?@#$%^&*+-_~.\\".contains(letra);
    let ponta = |letra: char| letra == '.' || corte(letra);
    let letras = |uma: &str| uma.contains(char::is_alphabetic);
    let jeito = |uma: &str| !guardar || !com_jeito_de_senha(uma).is_empty();
    let curto = |uma: &str| uma.len() < 5 && uma.bytes().all(|um| um.is_ascii_digit());
    let mut formas = vec![palavra.trim_matches(ponta), miolo(palavra)];
    formas.retain(|uma| jeito(uma));
    let com_letra = letras(palavra.trim_start_matches("R$"));
    // Uma quantia só se repete inteira.
    let quantia = !com_letra && palavra.contains(',');
    // Estes três podem ser parte da senha ou separar uma palavra da outra. Valem os dois jeitos.
    for outros in ["", "&-_"] {
        let separa = |letra: char| corte(letra) || outros.contains(letra);
        let (mut rotulo, mut valor) = (false, false);
        for parte in palavra.split_inclusive(separa).filter(|_| !quantia) {
            let uma = parte.trim_end_matches(separa);
            let nua = uma.trim_matches(|letra: char| !letra.is_alphanumeric());
            let vale = |uma: &&&str| jeito(uma) && (!curto(uma) || !guardar && com_letra);
            formas.extend([uma, nua].iter().filter(|uma| valor || vale(uma)));
            rotulo |= letras(uma);
            let segue = valor && uma.is_empty() && !parte.ends_with('/');
            valor = segue || rotulo && parte.ends_with([':', '=']);
        }
    }
    // E pode ter qualquer sinal dentro: o que vem depois de um rótulo vale também inteiro. Só dos
    // primeiros, para o custo seguir o tamanho da palavra.
    let letra = palavra.find(char::is_alphabetic).unwrap_or(palavra.len());
    let rotulos = palavra.match_indices([':', '=']);
    for (onde, _) in rotulos.filter(|(onde, _)| *onde > letra).take(8) {
        let valor = &palavra[onde + 1..];
        if !valor.starts_with('/') {
            formas.extend([valor.trim_matches(ponta), miolo(valor)]);
        }
    }
    formas.retain(|uma| uma.chars().count() > 2);
    formas.iter().map(|uma| uma.to_lowercase()).collect()
}

/// O texto para a pessoa, que nunca vê uma marca. O original também não volta: a pergunta pode ser
/// falada em voz alta.
pub(crate) fn sem_marca(texto: &str) -> String {
    let (mut limpo, mut resto) = (String::new(), texto);
    while let Some(inicio) = resto.find('[') {
        limpo.push_str(&resto[..inicio]);
        resto = &resto[inicio..];
        // O modelo pode trocar a caixa ou pôr um espaço, e a citação pode cortar a marca no meio.
        let dentro = resto[1..].trim_start();
        let iguais = dentro.chars().zip(MARCA[1..].chars());
        let iguais = iguais.take_while(|(letra, da_marca)| letra.to_ascii_lowercase() == *da_marca);
        let depois = &dentro[iguais.count()..];
        if depois.len() + MARCA.len() == dentro.len() + 1 {
            let numero = depois
                .trim_start_matches(|letra: char| letra.is_whitespace() || letra.is_ascii_digit());
            resto = numero.strip_prefix(']').unwrap_or(numero);
        } else if depois.starts_with('…') {
            resto = depois;
        } else {
            limpo.push('[');
            resto = &resto[1..];
            continue;
        }
        limpo.push_str("•••");
    }
    limpo + resto
}

pub(crate) fn tem_marca(texto: &str) -> bool {
    let texto = texto.to_lowercase();
    let mut depois = texto.split('[').skip(1);
    depois.any(|depois| depois.trim_start().starts_with(&MARCA[1..]))
}

/// As regras de risco leem o nome já escondido, sem a palavra que as faria perguntar. Por isso,
/// mexer num item com algo escondido nunca é livre.
#[derive(Default)]
pub(crate) struct RegrasComMascara(Regras);

impl Decisor for RegrasComMascara {
    fn avaliar(
        &self,
        proposta: &Proposta,
        comeco: Option<&str>,
        aberto: Option<&AppAberto>,
    ) -> Result<Risco, SemAvaliacao> {
        com_marca(self.0.avaliar(proposta, comeco, aberto)?, proposta)
    }
}

fn com_marca(risco: Risco, proposta: &Proposta) -> Result<Risco, SemAvaliacao> {
    let marcado = |um: &&Elemento| {
        let campos = [&um.papel, &um.nome].into_iter();
        campos.chain(&um.detalhe).any(|campo| tem_marca(campo))
    };
    let Some(item) = proposta.elemento.filter(marcado) else {
        return Ok(risco);
    };
    let escondido = format!(
        "Uma parte de “{}” foi escondida do modelo de IA, porque pode ser um segredo. Confira na \
        tela qual item é antes de dizer sim.",
        item.nome
    );
    Ok(match risco {
        Risco::Livre => Risco::Confirmar(escondido),
        Risco::Confirmar(motivo) => Risco::Confirmar(format!("{motivo} {escondido}")),
        risco => risco,
    })
}

/// Conferir uma tela grande leva tempo. Os testes caem se isso rodar na thread de quem chama.
fn fora_da_tela() {
    debug_assert_eq!(std::thread::current().name(), Some(crate::cerebro::THREADS));
}
