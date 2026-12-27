# 0003. The syntax tree is s-expressions

- Status: accepted
- Date: 2026-12-23

## Context

The compiler is written in Lisp, and one of the things the project set out
to show was Lisp macros that write Rust.

## Decision

The parser turns Rust source into plain lists: `feet / 6` is
`(:binary :div (:path ("feet") nil) (:lit-int 6 nil))`. That tree is what
every later stage works on. What the checker finds out about a node, its
type above all, is kept in tables beside the tree and not in it.

`rust:parse` hands the tree to anyone who asks, and `rust:define-rust-macro`
defines a macro that is given such trees and returns one.

## Consequences

- A macro that is written in Lisp does what a procedural macro does in
  Rust, with nothing to build:
  [macros written in Lisp](../lisp-interop.md#macros-written-in-lisp).
- The tree can be printed, read and compared with the tools Lisp has, which
  is most of how the compiler is debugged. `:ast` at the prompt shows it.
- The shape of the tree is something that programs outside the compiler lean
  on, so it cannot be changed freely.
