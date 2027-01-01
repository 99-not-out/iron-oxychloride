# An `async fn` is a function that stops where it waits

An `async fn` gives its caller a future, and nothing of its body is run. What
polls the future runs it, up to the first `.await` of something that is not
ready, and is told `Poll::Pending`; the next poll goes on from there. clrust
compiles the body as it compiles any other, and the Lisp is then cut at each
`.await`: what comes after one is a closure, which the future keeps to go on
with.

There is no executor in Rust's library, and so there is none here. A small one
is a few lines:

```rust
/// Lets the others have a turn, once.
struct Turn(bool);

impl Future for Turn {
    type Output = ();

    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<()> {
        if self.0 {
            return Poll::Ready(());
        }
        self.0 = true;
        cx.waker().wake_by_ref();
        Poll::Pending
    }
}

async fn runner(name: &str, laps: u32, board: &RefCell<Vec<String>>) -> u32 {
    for lap in 1..=laps {
        Turn(false).await;
        board.borrow_mut().push(format!("{name} {lap}"));
    }
    laps
}

/// Polls each of them in its turn, until all are done.
fn run_all(mut tasks: VecDeque<Pin<Box<dyn Future<Output = u32> + '_>>>) -> u32 {
    let mut cx = Context::from_waker(Waker::noop());
    let mut total = 0;
    while let Some(mut task) = tasks.pop_front() {
        match task.as_mut().poll(&mut cx) {
            Poll::Ready(laps) => total += laps,
            Poll::Pending => tasks.push_back(task),
        }
    }
    total
}

fn main() {
    let board = Rc::new(RefCell::new(Vec::new()));
    let total = run_all(VecDeque::from([
        Box::pin(runner("hare", 2, &board)) as Pin<Box<dyn Future<Output = u32>>>,
        Box::pin(runner("tortoise", 3, &board)),
        Box::pin(async { runner("snail", 1, &board).await * 10 }),
    ]));
    println!("{}", board.borrow().join(", "));
    println!("{total} laps");
}
```

```
hare 1, tortoise 1, snail 1, hare 2, tortoise 2, tortoise 3
15 laps
```

- **What can be written**: `async fn`, in an `impl` and in a trait as well;
  `async { .. }` and `async move { .. }`; `async |x| ..`, a closure whose body
  waits; `.await`, wherever an expression can be; and the bounds
  `AsyncFn(u32) -> u32`, `AsyncFnMut` and `AsyncFnOnce`.
- **`std::future`**: `Future` and `IntoFuture`, which a program can implement;
  `ready`, `pending` and `poll_fn`, with the types that they give.
- **`std::task`**: `Context`, `Poll`, `Waker` and `Wake`. A `Waker` is made from
  an `Arc` of what has `Wake`, or is `Waker::noop()`. A `?` takes a
  `Poll<Result<..>>` apart.
- **`std::pin`**: `Pin`, `pin!`, `Box::pin`, `Rc::pin` and `Arc::pin`. A `Pin` is
  the pointer that is in it, and costs nothing: no value in Lisp is moved in a
  way that a program could notice. It is there for Rust's types alone.

The order in which things happen is Rust's. An `.await` polls what it waits for
at once, with the context that it was given itself, so a program does here what
it does under rustc, whichever executor runs it.

## What a future holds is dropped when it is

A future that is dropped before it is done goes no further. What it held where it
stopped is dropped, the innermost scope first, and then what it was given: which
is how a timeout gives up on what it no longer wants.

```rust
async fn transfer(from: Lock) {
    let _to = Lock("to");
    println!("both are held");
    pending::<()>().await;
    println!("never printed");
}

fn main() {
    let mut cx = Context::from_waker(Waker::noop());
    let mut transfer = Box::pin(transfer(Lock("from")));
    println!("nothing has happened yet");
    println!("{:?}", transfer.as_mut().poll(&mut cx));
    drop(transfer);
    println!("it was given up");
}
```

```
nothing has happened yet
both are held
Pending
to is let go
from is let go
it was given up
```

(`Lock` prints that it is let go when it is dropped.) The same is done when a
`return`, a `break` or a `?` leaves a scope that the function had waited in, and
when it panics. A future that has panicked, or is done, panics if it is polled
again, in rustc's words.

## It holds what it took, until it is done

What an `async fn` was given is lent for as long as the future is there, and so
is what an `async` block uses:

```rust
async fn twice(mut log: Log) -> usize {
    let first = log.add("one");
    let second = log.add("two");
    first.await + second.await
}
```

```
error[E0499]: cannot borrow `log` as mutable more than once at a time
  --> wrong.rs:12:18
    |
 12 |     let second = log.add("two");
    |                  ^ second mutable borrow occurs here
    |
 11 |     let first = log.add("one");
    |                 - first mutable borrow occurs here
    |
 13 |     first.await + second.await
    |     - first borrow later used here
```

`log.add("one").await` and then `log.add("two").await` is taken, as each is done
with before the next is made. An `async move` block takes what it uses, and what
was moved into one is gone (E0382).

## What the Lisp is

`clrust expand` shows an `async fn` before it is cut, with its waits in it. Of

```rust
async fn both(a: &str, b: &str) -> Result<u64, String> {
    Ok(size(a).await? + size(b).await?)
}
```

it shows

```lisp
(defun both (a b)
  "fn both(a: &str, b: &str) -> impl Future<Output = Result<u64, String>>"
  (declare (type string a b))
  (let ((a a) (b b))
    (make-async-block
     (async-lambda (task)
       (block async
         (let* ((a a) (b b))
           (ok
            (u64+
             (let ((r410
                    (let ((|THE FUTURE| (size a)))
                      (await |THE FUTURE| task))))
               (if (ok-p r410)
                   (ok-value r410)
                   (return-from async r410)))
             (let ((r412
                    (let ((|THE FUTURE| (size b)))
                      (await |THE FUTURE| task))))
               (if (ok-p r412)
                   (ok-value r412)
                   (return-from async r412))))))))
     nil '((:result :u64 :string)))))
```

`async-lambda` is a macro, and the one that does the cutting; what it makes of
this is not for reading. A form that no wait is in stays as it was. In the
debugger, the stack is that of the poll that is going on, as it is in Rust.

From Lisp the function gives a future, which Lisp cannot run by itself. It hands
it to a function of Rust's that does, and a generic one will do, since a future
says what it gives. With `size` from the same file, and a `block_on` that polls
until what it was given is ready:

```lisp
(block-on (size "a/b"))                       ; => #S(RUST:OK :VALUE 3)
(rust:value (block-on (size "a/b")))          ; => 3
```

A future in a `Box<dyn Future<..>>` does not say what it gives, and is for
functions that take one of those.

## What it costs

A future is made on the heap, and so is a closure for each wait that is come to.
To call an `async fn`, wait for what is ready, and drop the future took 50 ns
here, where rustc often leaves nothing of it. A variable that is used after an
`.await` is kept in a closure, so a loop that counts across one is slower than a
loop that does not. Nothing else is: only functions that wait are cut.

## What is left out

- **tokio cannot be used**: it stands on the system's own calls, which clrust has
  no way to make. A crate that needs it compiles with another of that name in its
  place, written over std alone. [Confluent's Kafka client](../confluent.md) does,
  and the one that it uses has what that client asks for, and no more.
- **`RawWaker` and its table** are not there. `Wake` does what they are for.
- **No future is asked whether it is `Send`.** rustc refuses to send one to
  another thread that took an `Rc`, or has one in a variable across an `.await`.
  Here it is let through, to `thread::spawn` and where a bound says `F: Send`.
- **`Unpin` is read and not checked.** `Pin::new` takes a pointer to anything,
  where rustc wants what it points to to be `Unpin` (E0277).
- **An `async fn` that waits for itself** compiles without the `Box::pin` that
  rustc asks for (E0733).
- **`impl AsyncFn(u32) -> u32` takes an `async fn`, an `async` closure and a
  closure that gives an `async` block**, and not one that gives another kind of
  future, as `|n| ready(n)` does. `F: Fn(u32) -> Fut, Fut: Future<Output = u32>`
  takes any.
- **What an `.await` gives is not followed to what the future was lent**, so a
  mistake in how long that is used is not always found. What is refused is
  refused rightly.

---

[The other reference pages](README.md) · [Known gaps](../known-gaps.md) · [All the documentation](../README.md)
