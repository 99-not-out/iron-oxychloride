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
descriptor, `io::stdout()` is `*standard-output*`, and where Rust takes
something to read from or write to, any Lisp stream will do:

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

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
