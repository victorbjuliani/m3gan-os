//! Um disco que não deixa ler uma página, só para as leituras do SQLite na thread do teste.

use std::cell::{Cell, RefCell};
use std::ffi::{c_int, c_void};
use std::fs;
use std::mem::transmute;
use std::os::unix::fs::PermissionsExt;
use std::path::PathBuf;
use std::sync::{Once, OnceLock};

use rusqlite::ffi;

thread_local! {
    /// Onde começa a página que não se lê, e quantas leituras dela ainda falham.
    static FALHA: Cell<(i64, u32)> = const { Cell::new((0, 0)) };
    static FECHA: RefCell<Option<PathBuf>> = const { RefCell::new(None) };
}

/// Falha as próximas `vezes` leituras da página que começa em `onde`. Depois da falha, `fecha` também não
/// se lê por fora do SQLite.
pub(super) fn falhar(onde: usize, vezes: u32, fecha: Option<PathBuf>) {
    trocar_a_leitura();
    FALHA.set((onde as i64, vezes));
    FECHA.set(fecha);
}

/// Quantas das falhas pedidas ainda não aconteceram.
pub(super) fn faltam() -> u32 {
    FALHA.get().1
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
    let (pagina, vezes) = FALHA.get();
    if vezes == 0 || !(onde..onde + bytes as i64).contains(&(pagina + 50)) {
        // SAFETY: é a função que o SQLite chamaria, com os mesmos argumentos.
        return unsafe { ANTES.get().unwrap()(arquivo, para, bytes, onde) };
    }
    FALHA.set((pagina, vezes - 1));
    FECHA.with_borrow(|fecha| {
        if let Some(fecha) = fecha {
            fs::set_permissions(fecha, fs::Permissions::from_mode(0o000)).unwrap();
        }
    });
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
