# The syntax tree

clrust reads Rust into a tree of plain lists. `rust:parse` returns that tree,
`:ast` at the prompt prints it, and a macro that is written in Lisp with
`rust:define-rust-macro` is handed trees and returns one
([Lisp and Rust together](../lisp-interop.md#macros-written-in-lisp)).

```lisp
(rust:parse "feet / 6")
;; => ((:BINARY :DIV (:PATH ("feet") NIL) (:LIT-INT 6 NIL)))
```

A node is a list that begins with its kind, a keyword, and goes on with its
fields in their order. This page has every kind of node there is. It is made
from the declarations in `src/syntax/nodes.lisp`
([decision 0020](../adr/0020-the-kinds-of-node-are-declared.md)), and the
suite fails if it is not what they give.

A tree that a macro returns is checked against these declarations before it
is used. One that does not fit is refused where the macro was called, and
the error says which node is wrong, and how. Of a macro that returned
`(:binary :div (:lit-int 6 nil))`, it says:

```
(:BINARY :DIV (:LIT-INT 6 NIL)) has 2 fields, where a :BINARY has 3: OP, LHS and RHS
```

A declaration says what a node may hold. The parser makes no more than that,
and often less: the body of a `while` that it makes is always a `:block`,
and a macro may give any expression there. An item holds more than the
parser gave it once the compiler has placed it, which it has when a macro is
handed the item: see [Items](#items).

## How a field is described

| | |
| --- | --- |
| `expression`, `pattern`, `type`, `statement`, `item` | a node of that sort |
| a keyword, `:block` | a node of that kind |
| `string`, `integer`, `keyword`, `character`, `vector` | what Lisp calls so |
| `number` | an integer, a ratio or a float |
| `boolean` | `t` or `nil` |
| `anything` | whatever is there |
| `(optional x)` | an `x`, or `nil` |
| `(list x)` | a list, each of it an `x` |
| `(tuple x y)` | a list of an `x` and a `y` |
| `(pair x y)` | a cons of an `x` and a `y` |
| `(headed :in x)` | a cons of `:in` and an `x` |
| `(plist (name x))` | names as keywords, each with its `x` after it |
| `(member a b)` | `a` or `b` |
| `(satisfies f "a module")` | what the function `f` of the compiler is true of, which the words say |
| `(or x y)` | an `x` or a `y` |
| any other name | one of the [shapes](#shapes) at the end of the page |

A field after `&optional` may be left off the end of a node. Where the
fields come after `&key`, each is written after its name, as a keyword, in
any order, and one that is not written is `nil`.

## Expressions

- **`(:lit-int value suffix)`**: A whole number, `42` or `42u8`. `suffix` is the type written after it, as a keyword: `:u8`.
  - `value`: `integer`
  - `suffix`: `(optional keyword)`
- **`(:lit-float value suffix)`**: A number with a point or an exponent, `2.5` or `1e3f32`. The parser gives `value` exactly as it was written, as a ratio where it is no integer: 5/2. A macro may give a float of Lisp's. `suffix` is `:f32` or `:f64`.
  - `value`: `number`
  - `suffix`: `(optional keyword)`
- **`(:lit-bool value)`**: `true` or `false`.
  - `value`: `boolean`
- **`(:lit-char value)`**: A character, `'a'`.
  - `value`: `character`
- **`(:lit-str value)`**: A string, `"fathoms"`, with its escapes read.
  - `value`: `string`
- **`(:lit-bytes value)`**: A byte string, `b"fathoms"`: a vector of its bytes.
  - `value`: `vector`
- **`(:path segs targs &optional type-targs)`**: A name, `depth`, or a path, `Vec::new`. `targs` are the types that the last name is given, `parse::<u8>`; `type-targs` are those of the type before it, `Vec::<u8>::new`.
  - `segs`: `(list string)`
  - `targs`: `(list type)`
  - `type-targs`: `(list type)`
- **`(:qpath ty-syn trait-syn name &optional targs)`**: `<Type as Trait>::name`, or `<Type>::name` with no trait.
  - `ty-syn`: `type`
  - `trait-syn`: `(optional type)`
  - `name`: `string`
  - `targs`: `(list type)`
- **`(:unary op operand)`**: `-x`, `!x` or `*x`.
  - `op`: `(member :neg :not :deref)`
  - `operand`: `expression`
- **`(:binary op lhs rhs)`**: `lhs + rhs`, and everything else that is written between two operands: arithmetic, `&&` and `||`, the comparisons, and the operators on bits.
  - `op`: `(member :add :sub :mul :div :rem :and :or :eq :ne :lt :gt :le :ge :bit-and :bit-or :bit-xor :shl :shr)`
  - `lhs`: `expression`
  - `rhs`: `expression`
- **`(:assign lhs rhs)`**: `lhs = rhs`.
  - `lhs`: `expression`
  - `rhs`: `expression`
- **`(:op-assign op lhs rhs)`**: `lhs += rhs`, and the rest of its kind.
  - `op`: `(member :add :sub :mul :div :rem :bit-and :bit-or :bit-xor :shl :shr)`
  - `lhs`: `expression`
  - `rhs`: `expression`
- **`(:ref mut operand &optional raw)`**: `&x`, or `&mut x` where `mut` is true. `raw`: it is what a `&raw const x` or a `&raw mut x` makes its pointer of, the :CAST around it, and lends nothing.
  - `mut`: `boolean`
  - `operand`: `expression`
  - `raw`: `boolean`
- **`(:cast operand syn)`**: `x as u8`.
  - `operand`: `expression`
  - `syn`: `type`
- **`(:pinned operand)`**: `pin!(x)`: `operand` is a `&mut {x}`, which is pinned where it is.
  - `operand`: `expression`
- **`(:try operand)`**: `x?`.
  - `operand`: `expression`
- **`(:range lo hi inclusive)`**: `lo..hi`, or `lo..=hi` where `inclusive` is true. Either end may be left out: `..` is a range with neither.
  - `lo`: `(optional expression)`
  - `hi`: `(optional expression)`
  - `inclusive`: `boolean`
- **`(:field base name)`**: `base.name`; and `pair.0`, where `name` is "0".
  - `base`: `expression`
  - `name`: `string`
- **`(:index base index)`**: `base[index]`.
  - `base`: `expression`
  - `index`: `expression`
- **`(:call callee args)`**: `callee(args)`.
  - `callee`: `expression`
  - `args`: `(list expression)`
- **`(:method-call recv name targs args)`**: `recv.name(args)`. `targs` are the types that the method is given: `.collect::<Vec<u8>>()`.
  - `recv`: `expression`
  - `name`: `string`
  - `targs`: `(list type)`
  - `args`: `(list expression)`
- **`(:macro name args &optional texts)`**: A call of a macro that is the compiler's own, `println!("{}", n)`, or that Lisp defined. (A `macro_rules!` macro leaves no node: what it writes is read where its call was.) `texts` has the text of each argument, for the macros that say theirs again: `dbg!` and `assert!`.
  - `name`: `string`
  - `args`: `(list expression)`
  - `texts`: `(list (optional string))`
- **`(:tuple elements)`**: `(a, b)`. `()` is a tuple of nothing.
  - `elements`: `(list expression)`
- **`(:array elements)`**: `[a, b, c]`.
  - `elements`: `(list expression)`
- **`(:array-repeat element count)`**: `[element; count]`.
  - `element`: `expression`
  - `count`: `expression`
- **`(:vec-repeat element count)`**: `vec![element; count]`.
  - `element`: `expression`
  - `count`: `expression`
- **`(:struct-lit segs fields base &optional targs)`**: `Point { x: 1, ..base }`. `segs` is the path of the struct or of the variant, and `targs` the types that it is given, `Pair::<u8> { .. }`.
  - `segs`: `(list string)`
  - `fields`: `(list field-value)`
  - `base`: `(optional expression)`
  - `targs`: `(list type)`
- **`(:rest)`**: The `..` that ends `Point { x, .. }` with nothing after it: it is what that `:struct-lit` has as its base. It is right only in a struct that is assigned to, `Point { x, .. } = p`, which the parser makes a `:let` with a `:p-struct` of: so the node is left only where it is wrong, for the checker to say so.
- **`(:closure params ret body &optional move)`**: `|a, b: u8| a + b`. `ret` is the type after `->`; `move` is true of a `move` closure, and has the names of what one takes that takes only some of what it names whole: as the block of an `async |a| ..` does `a`.
  - `params`: `(list closure-parameter)`
  - `ret`: `(optional type)`
  - `body`: `expression`
  - `move`: `(or boolean (list string))`
- **`(:async closure whole)`**: `async { body }`, and `async move { body }`: `closure` is `|| { body }`, and `move || { body }`. `whole` is true of the one that the body of an `async fn` is.
  - `closure`: `:closure`
  - `whole`: `boolean`
- **`(:awaited poll)`**: What `x.await` comes to: the `T` of the `Poll<T>` that `poll` gives, which is asked again, each time that the future around it is polled, until it is ready.
  - `poll`: `expression`
- **`(:context)`**: The `&mut Context` that the `async` block around it is polled with.
- **`(:block stmts tail &optional unsafe)`**: `{ statements; tail }`: `tail` is the expression that the block ends with, which is its value. `unsafe` is T for an `unsafe { .. }`, and :CONST for a `const { .. }`, which is no more unsafe than a plain one.
  - `stmts`: `(list statement)`
  - `tail`: `(optional expression)`
  - `unsafe`: `(member nil t :const)`
- **`(:labeled-block label body)`**: `'outer: { ... }`, a block that a `break 'outer` leaves. `label` is the name without its quote, "outer", as it is in a loop and in a `break`.
  - `label`: `string`
  - `body`: `expression`
- **`(:if condition then else)`**: `if condition { then } else { else }`. An `else if` is an `:if` as the `else`.
  - `condition`: `expression`
  - `then`: `expression`
  - `else`: `(optional expression)`
- **`(:if-let pat scrutinee then else)`**: `if let pat = scrutinee { then } else { else }`. A condition of several, `if let Some(n) = a && n > 3 && let Some(m) = b`, is written out: as an `if` in an `if`, and where there is an `else`, in a `:labeled-block` that ends with it and that the `then` leaves.
  - `pat`: `pattern`
  - `scrutinee`: `expression`
  - `then`: `expression`
  - `else`: `(optional expression)`
- **`(:match scrutinee arms)`**: `match scrutinee { arms }`.
  - `scrutinee`: `expression`
  - `arms`: `(list arm)`
- **`(:chain-let pat scrutinee)`**: `let pat = scrutinee` in the guard of an arm of a `match`, `Some(x) if let Some(y) = x.get() => ..`: it stands there alone, or is joined by `&&` to what else the guard asks.
  - `pat`: `pattern`
  - `scrutinee`: `expression`
- **`(:matches scrutinee pat guard)`**: `matches!(scrutinee, pat if guard)`.
  - `scrutinee`: `expression`
  - `pat`: `pattern`
  - `guard`: `(optional expression)`
- **`(:loop body label)`**: `loop { body }`, or `'label: loop { body }`.
  - `body`: `expression`
  - `label`: `(optional string)`
- **`(:while condition body label)`**: `while condition { body }`.
  - `condition`: `expression`
  - `body`: `expression`
  - `label`: `(optional string)`
- **`(:while-let pat scrutinee body label)`**: `while let pat = scrutinee { body }`.
  - `pat`: `pattern`
  - `scrutinee`: `expression`
  - `body`: `expression`
  - `label`: `(optional string)`
- **`(:for pat iter body label)`**: `for pat in iter { body }`.
  - `pat`: `pattern`
  - `iter`: `expression`
  - `body`: `expression`
  - `label`: `(optional string)`
- **`(:break label value)`**: `break`, `break 'label`, `break value`.
  - `label`: `(optional string)`
  - `value`: `(optional expression)`
- **`(:continue label)`**: `continue`, or `continue 'label`.
  - `label`: `(optional string)`
- **`(:return value)`**: `return`, or `return value`.
  - `value`: `(optional expression)`

## Patterns

- **`(:p-wild)`**: `_`.
- **`(:p-rest)`**: `..` among the parts of a tuple or of a slice: the ones that are not named.
- **`(:p-bind name mut by-ref sub)`**: A name that is bound: `n`, `mut n`, `ref n`, `ref mut n`. `sub` is the pattern after `@`: `n @ 1..=9`.
  - `name`: `string`
  - `mut`: `boolean`
  - `by-ref`: `(member nil :ref :ref-mut)`
  - `sub`: `(optional pattern)`
- **`(:p-lit value)`**: A literal, `7` or `"north"`: `value` is its node. `-1` is a `:unary` of one.
  - `value`: `expression`
- **`(:p-range lo hi inclusive)`**: `1..=9`, `'a'..'z'`, `..10`, `0..`. Each end is a literal or the path of a constant.
  - `lo`: `(optional expression)`
  - `hi`: `(optional expression)`
  - `inclusive`: `boolean`
- **`(:p-ref mut sub)`**: `&sub`, or `&mut sub`.
  - `mut`: `boolean`
  - `sub`: `pattern`
- **`(:p-tuple elements)`**: `(a, b)`.
  - `elements`: `(list pattern)`
- **`(:p-slice elements)`**: `[first, .., last]`.
  - `elements`: `(list pattern)`
- **`(:p-path segs &optional qpath)`**: A path that is matched as it stands: `None`, `Shape::Dot`, a constant. With `qpath` it is the constant of an impl, `<u8 as Limit>::MAX`: `segs` is its name and `qpath` the expression that says whose.
  - `segs`: `(list string)`
  - `qpath`: `(optional :qpath)`
- **`(:p-tuple-struct segs elements)`**: `Some(n)`, `Shape::Circle(r, _)`.
  - `segs`: `(list string)`
  - `elements`: `(list pattern)`
- **`(:p-struct segs fields rest)`**: `Point { x, y: 0, .. }`. `rest` is true if it ends with `..`.
  - `segs`: `(list string)`
  - `fields`: `(list field-pattern)`
  - `rest`: `boolean`
- **`(:p-or alternatives)`**: `a | b`.
  - `alternatives`: `(list pattern)`

## Types

- **`(:t-path segs args)`**: A type by its name: `u8`, `Vec<u8>`, `std::fmt::Result`. `args` are the types that it is given.
  - `segs`: `(list string)`
  - `args`: `(list (or type :t-binding))`
- **`(:t-ref mut referent)`**: `&T`, or `&mut T`.
  - `mut`: `boolean`
  - `referent`: `type`
- **`(:t-ptr mut referent)`**: `*const T`, or `*mut T`: a raw pointer.
  - `mut`: `boolean`
  - `referent`: `type`
- **`(:t-tuple elements)`**: `(A, B)`. `()` is a tuple of nothing.
  - `elements`: `(list type)`
- **`(:t-array element length)`**: `[T; 4]`.
  - `element`: `type`
  - `length`: `expression`
- **`(:t-slice element)`**: `[T]`.
  - `element`: `type`
- **`(:t-fn params ret trait &optional unsafe)`**: `fn(u8) -> u8`; and `Fn(u8) -> u8`, where `trait` is "Fn", "FnMut" or "FnOnce". A function type with nothing after it returns `()`. `unsafe` is true of `unsafe fn(u8)`.
  - `params`: `(list type)`
  - `ret`: `type`
  - `trait`: `(optional string)`
  - `unsafe`: `boolean`
- **`(:t-dyn bounds impl)`**: `dyn Shape + Send`; or `impl Shape`, where `impl` is true.
  - `bounds`: `(list type)`
  - `impl`: `boolean`
- **`(:t-async output)`**: What an `async fn` that is written with `-> T` returns: the future of a `T`.
  - `output`: `type`
- **`(:t-qpath type trait name &optional args)`**: `<T as Iterator>::Item`.
  - `type`: `type`
  - `trait`: `(optional type)`
  - `name`: `string`
  - `args`: `(list type)`
- **`(:t-never)`**: `!`.
- **`(:t-const value)`**: The `3` of `first_chunk::<3>()`, and the `{ SLOTS * 2 }` of `Ring<u8, { SLOTS * 2 }>`: a value among the types that a path is given. One that is only a name is a `:t-path`, as a type is.
  - `value`: `expression`
- **`(:t-infer)`**: `_`, a type that is left to be found.

## Statements

- **`(:let pat ty init else)`**: `let pat: ty = init;`, and `let pat = init else { else };`.
  - `pat`: `pattern`
  - `ty`: `(optional type)`
  - `init`: `(optional expression)`
  - `else`: `(optional expression)`
- **`(:expr expression)`**: An expression as a statement: `tally(3);`.
  - `expression`: `expression`
- **`(:item item)`**: An item that is declared inside a block. `item` is NIL where what was written leaves nothing behind.
  - `item`: `(optional item)`

## Items

The fields of an item are written each after its name.

The compiler places every item of a program in its module before it checks anything, and writes in the item what it found: `module`, the module that the item is written in; `frames`, the `use`s of the blocks around an item that is inside a function; and `source`, in a program of several files, the text that the item was read from. The `name` of the item is from then on the name that it has in its module, which for an item inside a function has a `#` and the name of the function after it: `truck#hold`. A macro that is written in Lisp is handed its arguments after that, with all of this in them, and hands an item back as it found it.

- `module`: `(optional (satisfies module-p "a module"))`
- `frames`: `anything`
- `source`: `(optional file-text)`

The kinds of item:

- **`(:fn &key name params ret body self pub attrs at generics where lifetimes self-lifetime outlives self-hygiene self-pointer async unsafe)`**: A function. `body` is NIL for one that a trait or an `extern` block only declares. `self` says how a method takes `self`: `:value`, `:ref` for `&self`, `:mut` for `&mut self`; and `self-pointer` is there for one that is written with a pointer to a `Self`: the `Rc<Self>` of `self: Rc<Self>` and of `self: &Rc<Self>`. `at` is where its name is written. `lifetimes` are those it is declared with, each with the ones that it outlives; `self-lifetime` is the one in `&'a self`; `outlives` has each type parameter that is bound by lifetimes, with them. `self-hygiene` is there when a macro wrote the `self`. `unsafe` is true of an `unsafe fn`, and `async` of an `async fn`, whose body is an `async move` block by now, and whose `ret` is the future that it returns.
  - `name`: `string`
  - `params`: `(list parameter)`
  - `ret`: `(optional type)`
  - `body`: `(optional :block)`
  - `self`: `(member nil :value :ref :mut)`
  - `pub`: `visibility`
  - `attrs`: `(list attribute)`
  - `at`: `(optional position)`
  - `generics`: `(list generic)`
  - `where`: `(list where-clause)`
  - `lifetimes`: `(list (list string))`
  - `self-lifetime`: `(optional string)`
  - `outlives`: `(list (list string))`
  - `self-hygiene`: `anything`
  - `self-pointer`: `(optional type)`
  - `async`: `boolean`
  - `unsafe`: `boolean`
- **`(:struct &key name style fields pub attrs generics where lifetimes)`**: A struct. `style` is how it is written: `struct Mark;`, `struct Mark(u8);` or `struct Mark { depth: u8 }`. `lifetimes` is how many lifetimes it is declared with.
  - `name`: `string`
  - `style`: `(member :unit :tuple :named)`
  - `fields`: `(list field)`
  - `pub`: `visibility`
  - `attrs`: `(list attribute)`
  - `generics`: `(list generic)`
  - `where`: `(list where-clause)`
  - `lifetimes`: `integer`
- **`(:enum &key name variants pub attrs generics where lifetimes)`**: An enum.
  - `name`: `string`
  - `variants`: `(list variant)`
  - `pub`: `visibility`
  - `attrs`: `(list attribute)`
  - `generics`: `(list generic)`
  - `where`: `(list where-clause)`
  - `lifetimes`: `integer`
- **`(:impl &key type trait items attrs generics where unsized unsafe)`**: `impl Type { ... }`, or `impl Trait for Type { ... }`. `unsized` names those of its type parameters that are `?Sized`. `unsafe` is true of an `unsafe impl`.
  - `type`: `type`
  - `trait`: `(optional type)`
  - `items`: `(list (or :fn :const :assoc-type))`
  - `attrs`: `(list attribute)`
  - `generics`: `(list generic)`
  - `where`: `(list where-clause)`
  - `unsized`: `(list string)`
  - `unsafe`: `boolean`
- **`(:trait &key name params supers where items pub attrs unsafe known)`**: A trait. `supers` are the traits after its `:`, and `where` is what it asks of its implementors beside, as in `where u64: From<Self>`: with what it asks of its own parameters where it names them, `trait Store<K: Hash>`, as the clause `K: Hash`. `unsafe` is true of an `unsafe trait`. `known` are those of the clauses that are known to hold wherever the trait is known to be implemented: what `trait Names: Iterator<Item: Display>` says of the `Item`, and `type Row: IntoIterator<Item: Display>;` in it of the `Item` of a `Row`.
  - `name`: `string`
  - `params`: `(list alias-parameter)`
  - `supers`: `(list type)`
  - `where`: `(list where-clause)`
  - `items`: `(list (or :fn :const :assoc-type))`
  - `pub`: `visibility`
  - `attrs`: `(list attribute)`
  - `unsafe`: `boolean`
  - `known`: `(list where-clause)`
- **`(:assoc-type &key name type bounds generics where lifetimes)`**: `type Item = u32;` in an impl, or `type Item;` in a trait. `bounds` is what a trait asks of it, as in `type Item: Display + Clone;`. `generics` are the type parameters that it has of its own, `type Of<T>;`, and `lifetimes` is how many lifetimes, `type Item<'a>;`.
  - `name`: `string`
  - `type`: `(optional type)`
  - `bounds`: `(list type)`
  - `generics`: `(list generic)`
  - `where`: `(list where-clause)`
  - `lifetimes`: `integer`
- **`(:const &key name type value pub mut attrs)`**: `const NAME: Type = value;`. `value` is NIL for one that a trait only declares.
  - `name`: `string`
  - `type`: `type`
  - `value`: `(optional expression)`
  - `pub`: `visibility`
  - `mut`: `boolean`
  - `attrs`: `(list attribute)`
- **`(:static &key name type value pub mut attrs thread-local)`**: `static NAME: Type = value;`, or `static mut`. `thread-local` is true of one that a `thread_local!` declares.
  - `name`: `string`
  - `type`: `type`
  - `value`: `(optional expression)`
  - `pub`: `visibility`
  - `mut`: `boolean`
  - `attrs`: `(list attribute)`
  - `thread-local`: `boolean`
- **`(:type-alias &key name params type pub attrs)`**: `type Name<T> = Type;`.
  - `name`: `string`
  - `params`: `(list alias-parameter)`
  - `type`: `type`
  - `pub`: `visibility`
  - `attrs`: `(list attribute)`
- **`(:use &key imports pub extern-crate)`**: `use path;`. `extern-crate` is true of `extern crate alloc;`, which makes the crate a name as a `use` of it would, and for all of the crate where it is written in the crate itself.
  - `imports`: `(list import)`
  - `pub`: `visibility`
  - `extern-crate`: `boolean`
- **`(:mod &key name file items pub attrs source)`**: A module. `file` is true of `mod name;` for as long as its file has not been read. When it has, `items` are the items of the file, and `source` is its text.
  - `name`: `string`
  - `file`: `boolean`
  - `items`: `(list item)`
  - `pub`: `visibility`
  - `attrs`: `(list attribute)`
  - `source`: `(optional file-text)`
- **`(:extern-lisp &key fns)`**: `extern "Lisp" { fn ...; }`: functions that are Lisp's, declared with the types that Rust is to take them for.
  - `fns`: `(list :fn)`
- **`(:thread-locals &key items)`**: `thread_local! { static ...; }`, inside a block.
  - `items`: `(list :static)`

## Parts of other nodes

- **`(:t-binding name type)`**: `Item = u32` among the types that a trait is given: `Iterator<Item = u32>`.
  - `name`: `string`
  - `type`: `type`

## Shapes

What a field holds that is no node, and has parts of its own.

- **`program`**: `(list (or item statement expression))`. What `rust:parse` returns: the items, then the statements that are in no item, then the expression that the text ends with, if it ends with one.
- **`visibility`**: `(or (member nil :pub) (headed :in (list string)) (satisfies module-p "a module"))`. Who may name an item or a field: NIL for nobody outside its module, `:pub` for `pub`, and `(:in . path)` for `pub(crate)`, `pub(super)` and `pub(in path)`, with the path as it was written. Once the compiler has placed a struct, such a path on one of its fields is the module that the path names.
- **`attribute`**: `(list string)`. An attribute, `#[derive(Debug, Clone)]`, as the words inside it: `("derive" "Debug" "Clone")`. A `#[cfg(...)]` is answered as it is read and leaves no attribute.
- **`generic`**: `(tuple string (list type) (optional type) (optional type))`. A type parameter of a function, a struct, an enum or an impl, `T: Clone = u8`: its name, its bounds, and the type that it is when none is given. A const parameter, `const N: usize = 4`, has no bounds, and the type of its values after that.
- **`alias-parameter`**: `(tuple string (optional type) (optional type))`. A type parameter of a type alias or of a trait, `Rhs = Self`: its name, and the type that it is when none is given. A const parameter, `const N: usize`, has the type of its values after that.
- **`where-clause`**: `(tuple type (list type))`. `Option<T>: Debug` after `where`: the type, and its bounds.
- **`parameter`**: `(tuple pattern type)`. A parameter of a function, `(a, b): (u8, u8)`: its pattern, and its type. `self` is not among the parameters: `:fn` has a field for it.
- **`closure-parameter`**: `(tuple pattern (optional type))`. A parameter of a closure, `n` or `n: u8`: its pattern, and its type if it is given one.
- **`field`**: `(tuple string type visibility)`. A field as a struct or a variant declares it: its name, its type, and who may name it. The fields of a tuple struct are named "0", "1" and so on.
- **`variant`**: `(plist (name string) (style (member :unit :tuple :named)) (fields (list field)) (disc (optional expression)) (attrs (list attribute)))`. A variant: its name; whether it is written `Name`, `Name(..)` or `Name { .. }`; its fields; the number that it is given, `Name = 3` or `Name(..) = 3`; and its attributes. Each is written after its name: `(:name "Dot" :style :unit :fields nil :attrs nil)`.
- **`import`**: `(tuple (list string) (optional string) boolean)`. One path of a `use`: its names, the name after `as` if there is one, and whether it ends with `*`. `use a::{b, c as d};` has two of them.
- **`field-value`**: `(tuple string expression)`. `x: 1` in a struct literal: the field's name, and its value. `x` alone is the name and the path `x`.
- **`field-pattern`**: `(tuple string pattern)`. `x: 0` in a struct pattern: the field's name, and its pattern. `x` alone is the name and a binding of `x`.
- **`arm`**: `(tuple pattern (optional expression) expression)`. `pattern if guard => body`: the pattern, the guard if there is one, and the body.
- **`position`**: `(pair integer integer)`. Where something was written: `(line . column)`, both counted from 1.
- **`file-text`**: `(tuple string string integer)`. The text that something was read from, where that is not the text of the program itself: the text, the name that its file is shown by, and the line that the text begins at.
