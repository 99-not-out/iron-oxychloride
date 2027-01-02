# Files and streams are Lisp streams

A Rust `File` is a Lisp stream, and a Lisp stream is something that Rust can
read from and write to.

```rust
use std::fs::File;
use std::io::{self, BufRead, Write};
use std::path::Path;

fn number_lines(input: impl BufRead, out: &mut dyn Write) -> io::Result<usize> {
    let mut count = 0;
    for line in input.lines() {
        count += 1;
        writeln!(out, "{:>3}  {}", count, line?)?;
    }
    Ok(count)
}

fn open_log(path: &Path) -> io::Result<File> {
    let mut log = File::create(path)?;
    writeln!(log, "log opened")?;
    Ok(log)
}
```

Nothing in between wraps anything. A `File` is the SBCL stream on its
descriptor, `io::stdout()` goes to whatever `*standard-output*` is when it is
written to, and where Rust takes something to read from or write to, any Lisp
stream will do:

```lisp
(with-input-from-string (in (format nil "brig~%yawl~%"))
  (number-lines in *standard-output*))
;;   1  brig
;;   2  yawl
;; => #S(RUST:OK :VALUE 2)

(let ((log (rust:ok-value (open-log #p"ship.log"))))   ; a pathname is a &Path
  (format log "written by Lisp~%")                     ; to the File that Rust opened
  (close log))

(with-open-file (in "ship.log")                        ; Rust reads what Lisp opened
  (number-lines in (make-broadcast-stream)))           ; => #S(RUST:OK :VALUE 2)

(open-log "/no/such/dir/ship.log")                     ; a failure is returned, not signalled
;; => #S(RUST:ERR :VALUE #<io::Error Os { code: 2, kind: NotFound,
;;                                     message: "No such file or directory" }>)
(princ (rust:err-value *))
;; No such file or directory (os error 2)
```

| Rust | Lisp |
| --- | --- |
| `File` | the SBCL `fd-stream` on its descriptor: `read-line`, `format` and `close` work on it |
| `io::stdin()`, `io::stdout()`, `io::stderr()`, and what `println!` and `eprintln!` print to | `*standard-input*`, `*standard-output*`, `*error-output*`: bind them, and Rust is redirected |
| `impl Read`, `impl BufRead`, `impl Write`, `&mut dyn Write`, `Box<dyn Read>` | any Lisp stream, of bytes or of characters. A stream of characters is read as the UTF-8 of its text, and is written the text that the bytes are |
| `BufReader<R>`, `BufWriter<W>` | the reader or the writer itself. Only around a struct of the program's own, or a [`TcpStream`](network.md), does a `BufReader` hold bytes back, and is a `BUFFERED` |
| `io::Chain<A, B>`, which `reader.chain(next)` gives | a struct, `Chain`, written in Rust |
| `io::Repeat` | a `REPEATING`, with its byte |
| `io::Take<R>`, which `reader.take(limit)` gives | a `LIMITED`: the reader, and how many bytes of it are still to be had |
| `Cursor<T>`, and a `&[u8]` that is read from | a `BYTE-READER`: the bytes, and how far into them reading has got |
| a `&mut [u8]` that is written to | the place that holds it, which holds the room that is left once something has been written |
| `&Path`, `PathBuf`, `&OsStr` | `#<Path "a/b.txt">`; a Lisp pathname or string is taken as one |
| `io::Error` | a struct that `princ` prints as `{}` does and `prin1` as `{:?}`; its `kind()` is a keyword, `:not-found` |
| `io::Result<T>` | `(rust:ok v)` or `(rust:err e)` |
| a struct with `impl Read` or `impl Write` | the struct. What the trait provides (`read_to_string`, `lines`, `write_all`) calls its `read` or `write` |

What follows from this:

- **Output is not buffered.** What Rust has written to a `File` is in the
  file, so Lisp and Rust can take turns on one stream, and nothing is lost if
  it is never closed.
- **A `File` is closed when its owner is done with it**, as
  [a value with a `Drop` is](drop.md): at the end of its scope, when the
  struct or the `Vec` that holds it is dropped, when it is given to `drop`.
  Some are left for the garbage collector, which closes what it finds: a
  file whose `lines()`, `bytes()` or `split()` was left before the end, a
  `Stdio` that no `Command` was given, and a `File` that was handed to Lisp
  and that Lisp did not `close`. Should the system run out of descriptors,
  the collector is run and the file opened again.
- **A reader of the program's own is called as rustc's library calls it.**
  `bytes()` asks its `read` for one byte at a time; `read_to_end` for as much
  as the vector has room for, or for 32 bytes when it has none; a `BufReader`
  around it for 8192 at a time, stepping aside for a read that is larger. A
  `read` that fails with `ErrorKind::Interrupted` is tried again. So a reader
  that counts its calls counts what it would under rustc 1.100 when it is
  read into a `Vec` or a `String` that is empty, which is the usual case. Into
  one that holds something already, how much it is offered at a time follows
  the room that one has to spare, and a Lisp vector need not have what Rust's
  would: built a `push` at a time it mostly does, built with `push_str`,
  `extend`, `collect` or `format!` it mostly does not. What is read is the
  same either way. (Room for no more than 4 bytes in a `Vec`, or 16 in a
  `String`, is taken as none, `with_capacity` or not.) Writers are another
  matter: see [what is missing](../known-gaps.md).

## Readers and writers of the program's own

`Read`, `BufRead`, `Write` and `Seek` are for any struct or enum to have. What
a trait provides is there by what the impl says, and an impl may say it
otherwise: a `write_all`, a `read_to_end` or a `stream_position` of its own is
the one that is called, by the library too.

```rust
use std::io::{self, BufRead, Read, Seek, SeekFrom};

// A tape that is read from where its head stands.
struct Tape {
    bytes: Vec<u8>,
    head: usize,
}

impl Read for Tape {
    fn read(&mut self, room: &mut [u8]) -> io::Result<usize> {
        let count = self.fill_buf()?.read(room)?;
        self.consume(count);
        Ok(count)
    }
}

impl BufRead for Tape {
    fn fill_buf(&mut self) -> io::Result<&[u8]> {
        Ok(&self.bytes[self.head..])
    }
    fn consume(&mut self, count: usize) {
        self.head += count;
    }
}

impl Seek for Tape {
    fn seek(&mut self, to: SeekFrom) -> io::Result<u64> {
        let (from, by) = match to {
            SeekFrom::Start(at) => (0, at as i64),
            SeekFrom::Current(by) => (self.head, by),
            SeekFrom::End(by) => (self.bytes.len(), by),
        };
        self.head = (from as i64 + by).clamp(0, self.bytes.len() as i64) as usize;
        Ok(self.head as u64)
    }
}

fn main() -> io::Result<()> {
    let mut tape = Tape {
        bytes: b"side a\nside b\n".to_vec(),
        head: 0,
    };
    let mut line = String::new();
    tape.read_line(&mut line)?;
    println!("{line:?}, and the head is at {}", tape.stream_position()?);
    tape.seek(SeekFrom::End(-2))?;
    println!("{:?}", tape.by_ref().lines().next().transpose()?);
    tape.rewind()?;
    println!("{}", tape.lines().count());
    Ok(())
}
```

```
"side a\n", and the head is at 7
Some("b")
2
```

## The lock of a standard stream

`io::stdout().lock()` keeps every other thread from writing until what it gave
is dropped, whatever holds that: a variable, a struct, a `BufWriter`, a
`Box<dyn Write>`. It is the lock under which `println!` writes a line, so what
is written in pieces under it comes out in one.

```rust
use std::io::{self, Write};
use std::thread;

fn main() {
    thread::scope(|all| {
        for _ in 0..3 {
            all.spawn(|| {
                let mut out = io::stdout().lock();
                out.write_all(b"heave").unwrap();
                thread::yield_now();
                out.write_all(b" ho\n").unwrap();
            });
        }
    });
}
```

```
heave ho
heave ho
heave ho
```

A thread may lock what it has locked already. So it may standard input, where
Rust's own lock would have it wait for itself for ever. A program that is over
ends, though another thread should still have the lock.

## What the system knows of a file

A path comes apart into its `components()`. A file's `metadata()` has its
times, and under `std::os::unix::fs::MetadataExt` its number, its mode and its
links. What is open has a number too, which `std::os::fd` is about: a `File`
can be made of one and given up for one, and an `OwnedFd` is a `File` at run
time. `io::pipe()` makes a pipe, of which each end is a `File` as well: it can
be given to [another program](processes.md), or kept.

```rust
use std::fs::{self, File};
use std::io::{self, Read, Write};
use std::os::fd::AsRawFd;
use std::os::unix::fs::MetadataExt;
use std::path::{Component, Path};

fn main() -> io::Result<()> {
    for part in Path::new("/decks/../hold/./crate.txt").components() {
        match part {
            Component::Normal(name) => print!("{} ", name.to_string_lossy()),
            other => print!("{other:?} "),
        }
    }
    println!();

    let mut log = File::create("ship.log")?;
    log.write_all(b"08:00 cast off\n")?;
    let about = fs::metadata("ship.log")?;
    println!("{} bytes, {} name, mode {:o}", about.len(), about.nlink(), about.mode() & 0o777);
    println!("{}", about.modified()? >= about.created()?);

    // both are at the one place in the file
    let mut again = log.try_clone()?;
    again.write_all(b"08:10 under way\n")?;
    log.write_all(b"08:20 all well\n")?;
    print!("{}", fs::read_to_string("ship.log")?);

    let (mut reader, mut writer) = io::pipe()?;
    writer.write_all(b"ahoy")?;
    println!("{}", reader.as_raw_fd() == writer.as_raw_fd());
    drop(writer); // which is the end, to who reads
    let mut heard = String::new();
    reader.read_to_string(&mut heard)?;
    println!("{heard}");
    Ok(())
}
```

```
RootDir decks ParentDir hold crate.txt 
15 bytes, 1 name, mode 644
true
08:00 cast off
08:10 under way
08:20 all well
false
ahoy
```

What SBCL's own `stat` leaves out is asked of the system, on macOS and on Linux:
on another one a file's times are in whole seconds, and `created()` is an `Err`.
A [`TcpStream`](network.md) tells its number and is not made of one.

## What an error was made of

An `io::Error` keeps what it was given. `get_ref` and `get_mut` lend it,
`into_inner` hands it over, and `downcast` does where it is of the type that is
asked for. A `dyn Error` can be asked that too: it has `is`, `downcast_ref`,
`downcast_mut` and, in a `Box`, `downcast`.

```rust
use std::error::Error;
use std::fmt;
use std::io;

#[derive(Debug)]
struct Leak(u32);

impl fmt::Display for Leak {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "{} litres lost", self.0)
    }
}

impl Error for Leak {}

fn pump(litres: u32) -> io::Result<u32> {
    match litres {
        0..=9 => Err(io::Error::other(Leak(10 - litres))),
        _ => Ok(litres),
    }
}

fn main() {
    let e = pump(7).unwrap_err();
    let leak = e.get_ref().and_then(|inner| inner.downcast_ref::<Leak>());
    println!("{e}: {leak:?}");

    let e: Box<dyn Error> = pump(4).unwrap_err().into();
    match e.downcast::<io::Error>() {
        Ok(e) => println!("{:?}, {:?}", e.kind(), e.into_inner()),
        Err(other) => println!("something else: {other}"),
    }
}
```

```
3 litres lost: Some(Leak(3))
Other, Some(Leak(6))
```

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
