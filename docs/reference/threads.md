# A thread is a Lisp thread

`thread::spawn` starts a thread of the Lisp's own, under the name it was
given, and what the thread runs is the Lisp function that the closure is:

```rust
use std::sync::mpsc::{self, Sender};
use std::thread::{self, JoinHandle};

struct Watch {
    calls: Sender<String>,
    keeper: JoinHandle<usize>,
}

impl Watch {
    fn keep(name: &str) -> Watch {
        let (calls, heard) = mpsc::channel::<String>();
        let keeper = thread::Builder::new()
            .name(name.to_string())
            .spawn(move || heard.iter().count())
            .unwrap();
        Watch { calls, keeper }
    }

    fn report(&self, sighting: &str) {
        self.calls.send(sighting.to_string()).unwrap();
    }

    fn stand_down(self) -> usize {
        drop(self.calls);
        self.keeper.join().unwrap()
    }
}
```

```lisp
(defvar *watch* (watch.keep "night watch"))
(mapcar #'sb-thread:thread-name (sb-thread:list-all-threads))
;; => ("night watch" "main thread")
(watch.report *watch* "a light to the north")
(watch.stand-down *watch*)                    ; => 1
```

That is from `examples/crew.rs`, which has the rest as well: cranes that
unload one hold between them, behind an `Arc<Mutex<..>>`, and report down a
channel; two threads that only borrow what they search, in a `thread::scope`;
and a thread that panics.

- **`std::thread`**: `spawn`, `scope`, `Builder`, `current`, `park`,
  `park_timeout`, `yield_now`, `sleep` and `panicking`; a `JoinHandle` and a
  `ScopedJoinHandle` with `join`, `is_finished` and `thread`; a `Thread` with
  `id`, `name` and `unpark`.
- **`std::sync`**: `Arc` and its `Weak`, with what `Rc` has; `Mutex` and
  `RwLock`, with `try_lock` and its kin, `into_inner` and `get_mut`; `Condvar`
  (`wait`, `wait_while`, `wait_timeout`, `notify_one`, `notify_all`);
  `Barrier`; `mpsc::channel` and `sync_channel`, with `send`, `try_send`,
  `recv`, `try_recv`, `recv_timeout`, `iter` and `try_iter`; and `AtomicBool`
  and the atomic integers, with `load`, `store`, `swap`, `compare_exchange`,
  `fetch_update`, `fetch_add` and the other `fetch_`s.
- **What is made once**: `OnceLock` and `LazyLock`, which every thread may
  share; `OnceCell` and `LazyCell` from `std::cell`, which one thread keeps;
  and `Once`. A `OnceLock` has `get`, `get_mut`, `set`, `get_or_init`, `take`
  and `into_inner`. A `LazyLock` is looked through, as an `Rc` is:
  `RIGS.len()`, `*LIMIT + 1`, `&RIGS` where a `&HashMap` is wanted, and
  `LazyLock::force`. Whichever thread looks first runs the closure, and the
  others wait for it; a closure that panicked leaves the `LazyLock` poisoned
  for whoever looks next. `{:?}` shows one without looking: `LazyLock(<uninit>)`.
- **`thread_local!`**: each thread has its own of what it declares, made the
  first time the thread asks. There is `with` and `try_with`; for a `Cell`,
  `get`, `set`, `take` and `replace`; and for a `RefCell`, `set`, `take`,
  `replace`, `with_borrow` and `with_borrow_mut`. A thread drops its own as it
  ends, last made first, before whoever joins it goes on. A `Drop` that asks
  for another of them then finds it, unless that one had something to drop and
  was dropped already: `try_with` gives an `Err(AccessError)`, and `with`
  panics. The thread that runs `main` drops them when `main` is over, and at
  `process::exit`, as rustc's program does on macOS, where this was measured.
- **A panic ends the thread it is in, and no other.** It is reported where
  the program's errors go, as rustc's program reports it; whoever joins the
  thread gets an `Err`; and a `Mutex` or an `RwLock` that the thread had
  locked to write is poisoned, as Rust has it (`is_poisoned`, `clear_poison`,
  and the guard inside the `PoisonError`). An error of Lisp's in a thread
  that Rust started is taken the same way. No debugger opens: SLIME's is for
  the thread that you asked something of.
- **The main thread is a thread in this as well.** When a program's `main`
  panics, or a line at the `rust>` prompt does, the panic is reported, and
  then what was held is dropped by a thread for which `thread::panicking()`
  is true: a lock that it had is left poisoned.
- **What one `println!` prints comes out whole.** From when a program starts
  its second thread, its standard output and standard error take a line at a
  time from each thread. A line that a thread has not finished (`print!`) is
  handed over as far as it has got before the thread does anything that
  another could tell by: starts a thread or waits for one, asks for a lock or
  gives it back, sends or receives, writes to an atomic, parks, sleeps. So
  the two come out in the order that Rust's one buffer would give them. A
  thread prints where the thread that started it was printing: in the REPL,
  when that was the REPL.
- **A thread does not wait for a lock that it has.** One that locks a `Mutex`
  which it holds already panics, and so does one that asks for an `RwLock`
  which it holds to write. Rust promises only that such a thread will not
  return: there it may wait for ever. One that holds an `RwLock` to read, and
  asks to write to it, waits for ever here as well.
- **An atomic is given the ordering that it is asked for.** `Relaxed` reads
  or writes and no more. `Acquire`, `Release`, `AcqRel` and `SeqCst` put the
  barriers around it that they call for, which are SBCL's
  (`sb-thread:barrier`). An ordering that an operation cannot have, a store
  with `Acquire` or a load with `Release`, is a panic when it runs: `there is
  no such thing as an acquire store`. rustc refuses that as it compiles,
  where the ordering is written at the call. `compare_exchange_weak` does not
  fail by chance.
- **A thread has 2 MB of stack**, and the main thread 8 MB, as under rustc:
  [the compiler guide](../compiler-guide.md#how-deep-a-program-can-go) says
  what running out looks like. `Builder::stack_size` is taken and ignored,
  and so is `RUST_MIN_STACK`.

From Lisp:

- **A Rust function can be called from any Lisp thread**, by as many at once
  as there are. A `static` is a global variable of the Lisp's, and the same
  one for them all.
- **A Lisp thread that Rust did not start is a thread to Rust all the same.**
  `thread::current()` gives it its Lisp name and a `ThreadId` of its own, and
  it can park. The thread that the Lisp started in is `main`; so is the one
  that runs a program's `main`, whichever it is.
- **A Lisp function is something a thread can run**: `fn ashore(errand: fn()
  -> i64) -> JoinHandle<i64> { thread::spawn(errand) }` takes `(lambda () 42)`.
  It runs with the `*standard-output*`, `*error-output*`, `*standard-input*`,
  `*package*` and `rust:*args*` of the thread that started it, where a thread
  that Lisp makes has the global ones.
- **A Lisp thread has its own of a `thread_local!`** as well, for as long as
  it lives: `(rust:local-key-value *hails*)` is the calling thread's.
  Nothing drops those. And a `static` that is a `LazyLock` is made by
  whoever looks first, which may be Lisp: `(rust:lazy-value *rigs*)`.
- **An `Arc` is an `Rc`** whose counts are kept in step: `rust:rc-value` and
  `rust:rc-strong-count` work on it. A `Mutex` or an `RwLock` is a `RefCell`
  with a lock: `rust:ref-cell-value` reads what it holds, and asks nobody.
- **A guard that Rust returns to Lisp holds the lock** until Lisp passes it
  back by value or calls `rust:drop-value` on it, as
  [a `Ref` holds a borrow](refcell.md). A `JoinHandle`
  that Lisp drops leaves its thread to finish by itself.
- **A panic that Lisp handles is Lisp's.** When a Rust function that Lisp
  called panics, and Lisp deals with that, by `handler-case` or by leaving
  the debugger, what the function held is dropped on the way out and its
  locks are free again. They are not poisoned: no thread of Rust's ended.

What Rust refuses to give a thread, before the program runs, is refused here:

```rust
use std::thread;

fn main() {
    let mut sightings = 0;
    let lookout = thread::spawn(|| sightings += 1);
    lookout.join().unwrap();
    println!("{sightings}");
}
```

```
error[E0373]: closure may outlive the current function, but it borrows `sightings`, which is owned by the current function
  --> 5:33
   |
 5 |     let lookout = thread::spawn(|| sightings += 1);
   |                                 ^ may outlive borrowed value `sightings`
   |                   - function requires argument type to outlive `'static`
   |                                    - `sightings` is borrowed here
   = help: to force the closure to take ownership of `sightings` (and any other referenced variables), use the `move` keyword

error[E0502]: cannot borrow `sightings` as immutable because it is also borrowed as mutable
  --> 7:16
   |
 7 |     println!("{sightings}");
   |                ^ immutable borrow occurs here
   |
 5 |     let lookout = thread::spawn(|| sightings += 1);
   |                   - argument requires that `sightings` is borrowed for `'static`
   |                                 - mutable borrow occurs here
   |                                    - first borrow occurs due to use of `sightings` in closure
```

Nothing here needs this either: the count would have been kept alive, and
written to by one thread. It is what Rust promises, and so:

- **A thread may outlive whoever started it** (E0373, E0597). What
  `thread::spawn` or a `Builder` is given cannot borrow a variable of the
  function, nor hold a reference to one, and from then on the variable counts
  as lent for good. That holds through a closure that the thread is started
  in, too.
- **What a thread of a scope is lent, it keeps until the scope is over**
  (E0499, E0502, E0505, E0506). What a scope's `spawn` is given may borrow
  what the code around the scope has, since the scope waits. It keeps that
  until the scope's closure has been left: nothing in the closure may touch
  what a thread was lent to change, nor change what one was lent to read,
  even after the thread was joined. And a thread may not borrow what that
  closure makes for itself (E0373, E0597, E0716).
- **What a thread is given has to be safe to give it** (E0277): `Send`, to
  be moved there, and `Sync`, to be borrowed from there. An `Rc`, its `Weak`,
  a `Ref`, a `RefMut` and the guard of a lock are not `Send`. A `Cell`, a
  `RefCell`, an `Rc` and a `Receiver` are not `Sync`. A struct, an enum, a
  tuple, a `Vec`, an `Arc` and a `Mutex` are what their parts make them: an
  `Arc<Mutex<T>>` can go where an `Rc<Mutex<T>>` and an `Arc<RefCell<T>>`
  cannot. This is asked of what the closure takes, which is no more than the
  fields it names; of what the thread hands back; and of every `static`,
  which is all the threads' to borrow.
- **What was moved into a thread is gone** (E0382), as
  [any value that was moved](moves.md) is: what a
  `move` closure took, what was sent down a channel, a `JoinHandle` that was
  joined.

`tests/refuse/` has six programs of this kind, with 109 mistakes between
them. As with [what is lent](borrows.md), a program that
rustc compiles must never be refused, so these are left out:

- **A closure that gets to `spawn` some other way** than by being written
  there, or in the `let` of the variable that is handed over: through a
  parameter, say, or out of a `Vec`. Nothing is asked of it.
- **What the closure only takes apart**, in a `match`, an `if let` or a `let`
  with a pattern, and names nowhere else: that is
  [not among what it takes](borrows.md), so nothing is asked
  of that either.
- **`Send` and `Sync` in a bound** are read and not checked: `fn carry<T:
  Send>(load: T)` takes an `Rc`. A type parameter and a trait object are
  taken to be both. `unsafe impl Send for Handle {}` is believed: what is in a
  `Handle` is then not asked about.
- **A future** is taken to be both as well, [whatever is in
  it](async.md#what-is-left-out).
- **A reference that the function was handed**, and that it moves into a
  thread which may outlive whoever lent it (E0521).
- **Three ways that a thread of a scope borrows what it may not.** What the
  scope's closure owns because it is a `move` closure (E0373). What a thread
  borrows that is started through another closure,
  `let mut start = || { s.spawn(|| tally += 1); };` (E0521, E0597): called
  twice, that is two threads changing one thing at once. And what a thread's
  closure only copies a field out of with a `let` pattern,
  `let Gauge { mark } = gauge;` (E0373).

- **A reference that the closure given to `with` hands back**, as in
  `LABEL.with(|label| label)`: rustc refuses it, since the reference could
  outlive the thread whose value it points at.

And these are not there: `available_parallelism`, `Builder::spawn_scoped`,
`Condvar::wait_timeout_while` and `Once::call_once_force`. A closure
in a `Box`, a `Box<dyn FnOnce() -> u32 + Send>`, is given to `spawn` by a call
of it, and not by its name, `jobs.into_iter().map(thread::spawn)`.
Where a
`LazyCell` is shared between threads, the error names `LazyCell<T>`, and
rustc's a type inside it. A
`SendError`, a `TrySendError`, a `PoisonError` and a `TryLockError` can be
shown, unwrapped and matched as `Err(_)`, and a `PoisonError` gives up its
guard; but a pattern cannot take one apart, as in `Err(SendError(back))`.
What was sent is not had back from a `SendError` or a `TrySendError`
(`lost.0`), and none is made (`SendError(5)`, `TrySendError::Full("rope")`).

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
