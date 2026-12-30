// The default of each type of the library's that has one: of nothing, of
// nought, or of the default of what it holds.

use std::cell::*;
use std::cmp::Reverse;
use std::collections::*;
use std::ffi::OsString;
use std::marker::PhantomData;
use std::path::PathBuf;
use std::rc::*;
use std::sync::atomic::*;
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;
#[derive(Default, Debug)]
struct Log {
    n: Cell<u8>,
    a: Arc<AtomicU32>,
    m: Arc<Mutex<Vec<u8>>>,
    o: OnceCell<u8>,
    l: OnceLock<String>,
    w: Weak<u8>,
    r: Reverse<u8>,
    p: PhantomData<u8>,
    d: Duration,
    b: AtomicBool,
    i: AtomicUsize,
}
fn main() {
    let log = Log::default();
    log.a.fetch_add(2, Ordering::SeqCst);
    log.o.set(3).unwrap();
    log.i.store(5, Ordering::SeqCst);
    println!("{:?}", log);
    let a: AtomicI8 = Default::default();
    let b = AtomicBool::default();
    let c = Arc::<AtomicU64>::default();
    println!("{:?} {:?} {:?}", a, b, c);
    let x: (Rc<str>, Box<str>, Box<[u8]>, PathBuf, OsString, Rc<[u8]>) = Default::default();
    println!("{:?}", x);
    let y = [OnceLock::<u8>::default(), OnceLock::from(3)];
    println!("{:?} {:?}", y, AtomicU8::from(7));
}
