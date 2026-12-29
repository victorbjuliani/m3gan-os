//! Um disco que não deixa ler uma página, só para as leituras do SQLite na thread do teste.

use std::cell::RefCell;
use std::collections::BTreeSet;
use std::ffi::{c_int, c_void};
use std::fs;
use std::mem::{ManuallyDrop, transmute};
use std::os::fd::FromRawFd;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::sync::{Once, OnceLock};

use rusqlite::ffi;

/// O arquivo e onde começa a página dele que não se lê, e quantas leituras dela ainda falham.
type Falha = (PathBuf, i64, u32);

thread_local! {
    static FALHA: RefCell<Option<Falha>> = const { RefCell::new(None) };
    /// O número, no disco, de cada arquivo que o SQLite leu.
    static LIDOS: RefCell<BTreeSet<u64>> = const { RefCell::new(BTreeSet::new()) };
}

/// Falha as próximas `vezes` leituras da página de `arquivo` que começa em `onde`.
pub(super) fn falhar(arquivo: &Path, onde: usize, vezes: u32) {
    trocar_a_leitura();
    FALHA.set(Some((arquivo.into(), onde as i64, vezes)));
}

/// O disco volta a ler. Devolve quantas das falhas pedidas não aconteceram.
pub(super) fn parar() -> u32 {
    FALHA.take().unwrap().2
}

/// Os arquivos que o SQLite leu nesta thread desde a última chamada.
pub(super) fn lidos() -> BTreeSet<u64> {
    trocar_a_leitura();
    LIDOS.take()
}

/// Se esta leitura é uma das que falham.
fn falha(arquivo: c_int, onde: i64, bytes: usize) -> bool {
    // SAFETY: o SQLite está com o arquivo aberto. Ele não é fechado aqui, o que soltaria a trava.
    let aberto = ManuallyDrop::new(unsafe { fs::File::from_raw_fd(arquivo) });
    let numero = aberto.metadata().unwrap().ino();
    LIDOS.with_borrow_mut(|lidos| lidos.insert(numero));
    FALHA.with_borrow_mut(|falha| {
        let Some((ruim, pagina, vezes)) = falha else {
            return false;
        };
        let na_pagina = onde < *pagina + 4096 && *pagina < onde + bytes as i64;
        let mesmo = fs::metadata(ruim).is_ok_and(|ruim| ruim.ino() == numero);
        if !mesmo || !na_pagina || *vezes == 0 {
            return false;
        }
        *vezes -= 1;
        true
    })
}

unsafe extern "C" {
    #[cfg_attr(target_vendor = "apple", link_name = "__error")]
    #[cfg_attr(not(target_vendor = "apple"), link_name = "__errno_location")]
    fn errno() -> *mut c_int;
}

type Qualquer = unsafe extern "C" fn();
type Le = unsafe extern "C" fn(c_int, *mut c_void, usize, i64) -> isize;

/// A função do sistema que o SQLite usava.
static ANTES: OnceLock<Le> = OnceLock::new();

unsafe extern "C" fn le(arquivo: c_int, para: *mut c_void, bytes: usize, onde: i64) -> isize {
    const EIO: c_int = 5;
    if !falha(arquivo, onde, bytes) {
        // SAFETY: é a função que o SQLite chamaria, com os mesmos argumentos.
        return unsafe { ANTES.get().unwrap()(arquivo, para, bytes, onde) };
    }
    // SAFETY: a libc devolve o endereço do `errno` desta thread.
    unsafe { *errno() = EIO };
    -1
}

fn trocar_a_leitura() {
    static TROCA: Once = Once::new();
    // SAFETY: o VFS vale até o fim do processo, e a interface do SQLite prevê esta troca nos testes. A função
    // nova tem a assinatura da antiga, que é a `pread` no Linux e no Mac.
    TROCA.call_once(|| unsafe {
        let vfs = ffi::sqlite3_vfs_find(std::ptr::null());
        let antes = (*vfs).xGetSystemCall.unwrap()(vfs, c"pread".as_ptr()).unwrap();
        ANTES.set(transmute::<Qualquer, Le>(antes)).unwrap();
        let nova = Some(transmute::<Le, Qualquer>(le));
        (*vfs).xSetSystemCall.unwrap()(vfs, c"pread".as_ptr(), nova);
    });
}
