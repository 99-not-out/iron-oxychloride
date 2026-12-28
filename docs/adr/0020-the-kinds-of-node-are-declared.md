# 0020. The kinds of node in the syntax tree are declared, and every tree is checked against them

- Status: accepted
- Date: 2026-12-28

## Context

The syntax tree is plain lists
([0003](0003-the-syntax-tree-is-s-expressions.md)): `(:binary op lhs
rhs)`. The parser and the expander of macros make eighty kinds of node,
and the checkers and the back end take them apart in some 170 places.

What a kind of node holds is written in two places only: the code that makes
it and the code that takes it apart. Nothing says that the two agree. A
field that is added to a node is found by whatever breaks, and a tree that a
macro written in Lisp hands back (`rust:define-rust-macro`) is found wrong,
if it is, somewhere deep in a checker.

What is known of a node beside its fields is kept in twelve tables that are
keyed on the node. Since the fixes of December 2026 those are in a register,
so that a copy of a tree keeps what was known of the tree. That part needs
nothing more.

## Decision

- **Each kind of node is declared once, in one file:**
  `(defnode :unary expression ((op (member :neg :not :deref)) (operand
  expression)) "...")`, what sort of node it is, its fields in their order
  and what each of them holds.
- **A declaration says what a node may hold for the code that takes it
  apart.** The parser makes no more than that, and often less: the body of
  a `while` that it makes is always a block, where a macro may give any
  expression.
- **A tree is checked against the declarations.** The suite checks the tree
  of every test program, as it is read and again as the compiler leaves it,
  and a tree that a macro written in Lisp returns is checked before it is
  used.
- **What the compiler writes in a node after it is read is declared with
  it.** It places every item in its module before it checks anything, and
  writes in the item the module, the `use`s of the blocks around it and, in
  a program of several files, the text that it was read from. A macro
  written in Lisp is handed its arguments after that, and may hand an item
  back as it found it: so those fields are declared for every item, and
  nothing else may be written in one.
- The tree stays lists, and `rust:parse` prints what it printed.
- **The code that takes nodes apart is not rewritten.** New code, and a file
  that is being worked on anyway, may take a node apart by the names that
  its declaration gives (`with-fields`). The checker and the back end, which
  are written with a list of fields for each kind of expression (`defcheck`,
  `defgen`), are held to the declarations where they stand: with a list
  that is not the declaration's, the compiler is not built.
- The twelve tables stay as they are.

## Consequences

- The declarations are the reference of the tree: one place to read what a
  node is. A page of the documentation is made from it,
  [the syntax tree](../reference/syntax-tree.md), and the suite fails when
  the page is not what the declarations give.
- A maker and a taker that disagree are found by the suite, at the node, or
  sooner: when the compiler is built.
- A macro written in Lisp that returns a tree of the wrong shape is told
  which node is wrong, and how.
- Eighty declarations of nodes to write and to keep, sixteen of what
  their fields hold and one of what the compiler writes in an item: the
  check fails when the parser makes a node that is not declared, and when a
  kind is declared that no test program makes.
- Nothing that a Rust program does changes. That holds for a program whose
  macros are written in Lisp as well, as long as what they return is the
  tree that they were handed or one made as the declarations say.
- Unwelcome: a macro written in Lisp that returned a node cut short, with
  the fields left off that would have been `NIL`, was compiled where the
  code that takes that node apart happened to read past its end. It is
  refused now, and told what the node is to have.

## Alternatives weighed

**Structures or classes for nodes.** This overturns 0003: a tree would no
longer print, read and quote as a list, which is what lets a Lisp macro
write Rust, and every place that takes a node apart would be written again.

**An accessor for every field, and the 170 places rewritten to use them.**
A large change that alters nothing a program does. It is left to happen
where a file is being worked on for another reason.

**One record for each node in place of the twelve tables.** The register
already gives what that would: nothing is forgotten when a tree is copied.
