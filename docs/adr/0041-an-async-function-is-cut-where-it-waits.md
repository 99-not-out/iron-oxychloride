# 0041. An async function is cut where it waits

- Status: accepted
- Date: 2027-01-01

## Context

`async` is the largest thing in everyday Rust that clrust has not. Confluent's
Kafka client is written with it throughout: 359 `async fn`s, 108 `async`
blocks and 535 `.await`s, over tokio. A program of that kind is most of what
talks to a network in Rust.

An `async fn` returns a future, and does nothing until the future is polled. A
poll runs it up to an `.await` of what is not ready, and gives `Pending`. The
next poll goes on from there. What is dropped before it is done drops what it
holds at that place, which is how a `select!` and a timeout give up on what
they no longer want. rustc makes a state machine of each such function. Lisp
has no form that stops in its middle.

## Decision

**The body of an `async fn` or block is compiled as any other body is, and the
Lisp that comes of it is then cut at each `.await`**: what comes after the
`.await` becomes a closure, and the future keeps that closure to go on with. The
checks of types, moves, borrows and drops, and the code generator, learn what an
`.await` is, and nothing of how it is done.

The cutting works on Lisp whose macros are all expanded (SBCL's own walker does
that), so it has only Lisp's special forms to know: sixteen of them. A branch or a
loop with an `.await` in it becomes local functions that call each other. What
has none stays the form that it was. A function without an `.await` is not
looked at.

**What is dropped at the end of a scope is kept in a list of the future's.** An
`unwind-protect` cannot be left and come back to. In its place the future notes
what is to be done, and does it when the scope ends, when a `return`, a `break`
or a `?` leaves it, when there is a panic, and when the future is dropped
halfway.

**A future is polled as Rust says.** `std::future`, `std::task` and `std::pin`
come with it: `Future` and `IntoFuture`, which a program can implement;
`Context`, `Waker`, `Wake`, `Poll`; `ready`, `pending`, `poll_fn`; `Pin`, `pin!`
and `Box::pin`; `dyn Future`. An `.await` polls what it waits for with the
context that it was given itself, so the order of what happens is Rust's, and any
executor that is written in Rust will do. A `Pin` is what it points to, as a
`Box` is: nothing in Lisp moves that a program could notice.

**There is no executor in clrust, as there is none in Rust's library.** tokio is
a crate, and the real one stands on the system's own calls, through `libc` and
`mio`, which clrust has no way to make. For the client there will be a small one
in plain Rust, over threads and std's sockets, beside the other stand-ins of its
example, as `examples/kafka` has them: tasks, timers, `select!`, channels, locks
and a `TcpStream`, which are what the client uses.

## What was tried

A throwaway did the cutting, in a copy of the repository, and treated **every**
call from one Rust function to another as a wait. The suite's programs then ran,
against what rustc had printed:

| | |
| --- | --- |
| programs run | 545 |
| the same as rustc's, word for word | 537 |
| a test of very deep recursion, which ran out of stack | 1 |
| that cannot be run in this way, cut or not | 7 |
| cuts made | 11,726 |
| functions that could not be cut | 3 |

Another function, with a loop, a `?`, a `match` and seven things to drop, was
called twice, stopped at each of the 26 waits in turn, and dropped there. Real `async` under
rustc was stopped at the same places. What they printed was the same each time.

A wait for what is ready took 7 ns. rustc's takes 1.

## Consequences

- Only functions that wait are changed, and how fast the rest runs is not.
- A variable that is used after an `.await` is kept in a closure, so a loop that
  counts across one is slower than a loop that does not.
- A future is made on the heap, and so is a closure for each wait.
- The Lisp of an async function, as `clrust expand` shows it, will be shown
  before it is cut, with `(await ...)` in it. After that nobody could read it. In
  the debugger, the stack is that of the poll, as it is in Rust.
- rustc refuses to send a future to another thread that took an `Rc`, or holds one
  across an `.await`. Here nothing is asked of a future, and it is let through.
  That is a known gap.
- The real tokio will not compile. Neither will a crate that needs it to.

## Not chosen

- **A thread for each future**, which waits where the future does. It needs no
  cutting, and every form of Lisp would do. But a switch from one thread to
  another took 6,700 ns here, and to start one 37,000. A future that is dropped
  halfway would have to unwind in another thread. And a program that counts on a
  current-thread runtime, where nothing runs at the same time, would be wrong in
  ways that come and go.
- **A state machine, as rustc makes.** It would be faster than closures. It needs
  each variable that lives across a wait to be found and given a place, and a jump
  into the middle of a loop, which Lisp has no form for. It can come later in the
  place of the cutting, with nothing else to change.
- **Cutting Rust's tree and not the Lisp.** There are 41 kinds of expression
  that an `.await` can be in, and each says for itself how it is compiled. Lisp has
  sixteen forms.
- **Running an `async fn` at once, when it is called.** Much would work, and a
  `select!`, a timeout and two tasks that talk to each other would not.
