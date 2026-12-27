# 0017. Emacs through SLIME, in a configuration of its own

- Status: accepted
- Date: 2026-12-23

## Context

The project was to be shown in Emacs: compiling a Rust function with a key,
landing in the Lisp debugger on a panic, answering it with a restart. Emacs
has two environments for Common Lisp that could carry that, SLIME and SLY.
And whoever tries the demo has an Emacs configuration of their own, which
the demo has no business changing.

## Decision

The Emacs side is a minor mode, `clrust-mode`, built on SLIME. It sends Rust
to the Lisp that SLIME is connected to and uses SLIME's own debugger,
inspector, tracing and prompt for everything else.

`bin/clrust-emacs` starts Emacs with a configuration that is the project's
own: `emacs/init.el`, with SLIME and rust-mode installed under `emacs/` on
the first run. The user's `~/.emacs.d` is not read and not written.

## Consequences

- The demo runs with one command, and leaves nothing behind outside the
  project.
- The debugger that a Rust panic lands in is the one Lisp programmers know,
  with nothing of clrust's in the way.
- The first run needs the network, to fetch the two packages.
- The mode can be loaded into someone's own Emacs as well, where SLIME is
  theirs to install: [from your own configuration](../emacs.md#from-your-own-configuration).
- It is tested through a real SLIME session in batch, `tests/emacs.sh`,
  which is slow and wants a quiet machine.

## Alternatives weighed

**SLY** was the other candidate, and would have done as well for what the
mode needs. SLIME was chosen as the one that follows new SBCL releases most
closely.

See [the Emacs mode](../emacs.md).
