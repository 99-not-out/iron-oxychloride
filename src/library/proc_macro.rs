//! The crate `proc_macro`: what a macro is given, and what it gives back
//! (docs/adr/0034). It is a crate like another, compiled as one. What is
//! known of Rust's own text is asked of the compiler, by the functions of the
//! `extern "Lisp"` block: src/syntax/proc-macros.lisp has them.

use std::error::Error;
use std::fmt;
use std::path::PathBuf;
use std::rc::Rc;
use std::str::FromStr;

// A stream goes from the one to the other a token at a time: what kind it is
// (see `kind` below), its text, where it is, and how it stands to the next.
extern "Lisp" {
    /// Go on to the next token of what there is to take: its kind.
    #[link_name = "clrust.compiler::pm-next"]
    fn next_kind() -> u32;
    #[link_name = "clrust.compiler::pm-text"]
    fn next_text() -> String;
    #[link_name = "clrust.compiler::pm-span"]
    fn next_span() -> u32;
    #[link_name = "clrust.compiler::pm-joined"]
    fn next_joined() -> u32;

    /// What is put from here on is a stream by itself.
    #[link_name = "clrust.compiler::pm-begin"]
    fn begin();
    #[link_name = "clrust.compiler::pm-put"]
    fn put(kind: u32, text: &str, span: u32, joined: u32);
    /// What was put since, as text.
    #[link_name = "clrust.compiler::pm-printed"]
    fn printed() -> String;

    /// Have the tokens of a text to take: what is wrong with it, or nothing.
    #[link_name = "clrust.compiler::pm-lex"]
    fn lex(text: &str) -> String;
    /// What is wrong with a text as a literal, or nothing.
    #[link_name = "clrust.compiler::pm-literal-trouble"]
    fn literal_trouble(text: &str) -> String;
    #[link_name = "clrust.compiler::pm-identifier-p"]
    fn is_identifier(text: &str) -> bool;

    #[link_name = "clrust.compiler::pm-call-site"]
    fn call_site() -> u32;
    #[link_name = "clrust.compiler::pm-mixed-site"]
    fn mixed_site() -> u32;
    #[link_name = "clrust.compiler::pm-running-p"]
    fn is_running() -> bool;
    /// The span from the start of one to the end of another.
    #[link_name = "clrust.compiler::pm-across"]
    fn across(from: u32, to: u32) -> u32;
    /// A place where one is, with the names that another has.
    #[link_name = "clrust.compiler::pm-resolved-at"]
    fn resolved_at(place: u32, names: u32) -> u32;
    /// The start of a span, or its end, as an empty one.
    #[link_name = "clrust.compiler::pm-edge"]
    fn edge(span: u32, end: bool) -> u32;
    #[link_name = "clrust.compiler::pm-line"]
    fn line_of(span: u32) -> usize;
    #[link_name = "clrust.compiler::pm-column"]
    fn column_of(span: u32) -> usize;
    #[link_name = "clrust.compiler::pm-offset"]
    fn offset_of(span: u32, end: bool) -> usize;
    #[link_name = "clrust.compiler::pm-file"]
    fn file_of(span: u32) -> String;
    #[link_name = "clrust.compiler::pm-on-disk-p"]
    fn is_on_disk(span: u32) -> bool;
    #[link_name = "clrust.compiler::pm-source-text"]
    fn source_text_of(span: u32) -> Option<String>;
}

mod kind {
    pub const END: u32 = 0;
    pub const IDENT: u32 = 1;
    pub const RAW_IDENT: u32 = 2;
    pub const PUNCT: u32 = 3;
    pub const LITERAL: u32 = 4;
    pub const OPEN: u32 = 5;
    pub const CLOSE: u32 = 6;
}

/// Is a macro being run by the compiler?
pub fn is_available() -> bool {
    is_running()
}

// ------------------------------------------------------------------
// Streams

/// A tree of a stream, and whether what comes next stood right against it in
/// the text that it was read from, where it was: a macro is not told, and it
/// is how the stream is printed. Of a group it says it of the two brackets.
#[derive(Clone)]
struct Entry {
    tree: TokenTree,
    joined: u32,
    opens: u32,
}

/// A row of trees, which is shared until one of those that have it changes it.
#[derive(Clone)]
pub struct TokenStream {
    trees: Rc<Vec<Entry>>,
}

#[derive(Debug)]
pub struct LexError(String);

impl fmt::Display for LexError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.0)
    }
}

impl Error for LexError {}

impl TokenStream {
    pub fn new() -> TokenStream {
        TokenStream { trees: Rc::new(Vec::new()) }
    }

    pub fn is_empty(&self) -> bool {
        self.trees.is_empty()
    }

    fn push(&mut self, tree: TokenTree) {
        Rc::make_mut(&mut self.trees).push(Entry { tree, joined: 0, opens: 0 });
    }

    /// What the compiler has to give, as far as a bracket that closes or the
    /// end; and where that bracket is.
    fn taken() -> (TokenStream, Span, u32) {
        let mut trees = Vec::new();
        loop {
            let kind = next_kind();
            if kind == kind::END {
                return (TokenStream { trees: Rc::new(trees) }, Span(0), 0);
            }
            let (span, mut joined) = (Span(next_span()), next_joined());
            let mut opens = 0;
            let tree = match kind {
                kind::CLOSE => return (TokenStream { trees: Rc::new(trees) }, span, joined),
                kind::OPEN => {
                    let delimiter = Delimiter::opened_by(&next_text());
                    let (stream, close, after) = TokenStream::taken();
                    opens = joined;
                    joined = after;
                    let whole = Span(across(span.0, close.0));
                    TokenTree::Group(Group { delimiter, stream, whole, open: span, close })
                }
                kind::PUNCT => {
                    let spacing = if joined > 1 { Spacing::Joint } else { Spacing::Alone };
                    TokenTree::Punct(Punct { ch: next_text().chars().next().unwrap(), spacing, span })
                }
                kind::LITERAL => TokenTree::Literal(Literal { text: next_text(), span }),
                _ => TokenTree::Ident(Ident { name: next_text(), raw: kind == kind::RAW_IDENT, span }),
            };
            trees.push(Entry { tree, joined, opens });
        }
    }

    fn put(&self) {
        for entry in self.trees.iter() {
            entry.put();
        }
    }
}

impl Entry {
    fn put(&self) {
        match &self.tree {
            TokenTree::Group(group) => {
                let (open, close) = group.delimiter.brackets();
                put(kind::OPEN, open, group.open.0, self.opens);
                group.stream.put();
                put(kind::CLOSE, close, group.close.0, self.joined);
            }
            TokenTree::Ident(ident) => {
                let kind = if ident.raw { kind::RAW_IDENT } else { kind::IDENT };
                put(kind, &ident.name, ident.span.0, self.joined)
            }
            TokenTree::Punct(punct) => {
                let joined = if punct.spacing == Spacing::Joint { 2 } else { self.joined };
                put(kind::PUNCT, punct.ch.encode_utf8(&mut [0; 4]), punct.span.0, joined)
            }
            TokenTree::Literal(literal) => {
                put(kind::LITERAL, &literal.text, literal.span.0, self.joined)
            }
        }
    }
}

/// The compiler takes what a macro is to be given from here, and hands over
/// here what it gave.
#[doc(hidden)]
pub fn __take() -> TokenStream {
    TokenStream::taken().0
}

#[doc(hidden)]
pub fn __give(stream: TokenStream) {
    stream.put()
}

impl Default for TokenStream {
    fn default() -> Self {
        TokenStream::new()
    }
}

impl FromStr for TokenStream {
    type Err = LexError;
    fn from_str(text: &str) -> Result<TokenStream, LexError> {
        let trouble = lex(text);
        if trouble.is_empty() {
            Ok(TokenStream::taken().0)
        } else {
            Err(LexError(trouble))
        }
    }
}

impl fmt::Display for TokenStream {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        begin();
        self.put();
        f.write_str(&printed())
    }
}

impl fmt::Debug for TokenStream {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("TokenStream ")?;
        f.debug_list().entries(self.trees.iter().map(|entry| &entry.tree)).finish()
    }
}

impl From<TokenTree> for TokenStream {
    fn from(tree: TokenTree) -> TokenStream {
        let mut stream = TokenStream::new();
        stream.push(tree);
        stream
    }
}

impl FromIterator<TokenTree> for TokenStream {
    fn from_iter<I: IntoIterator<Item = TokenTree>>(trees: I) -> Self {
        let mut stream = TokenStream::new();
        stream.extend(trees);
        stream
    }
}

impl FromIterator<TokenStream> for TokenStream {
    fn from_iter<I: IntoIterator<Item = TokenStream>>(streams: I) -> Self {
        let mut stream = TokenStream::new();
        stream.extend(streams);
        stream
    }
}

impl Extend<TokenTree> for TokenStream {
    fn extend<I: IntoIterator<Item = TokenTree>>(&mut self, trees: I) {
        for tree in trees {
            self.push(tree);
        }
    }
}

impl Extend<TokenStream> for TokenStream {
    fn extend<I: IntoIterator<Item = TokenStream>>(&mut self, streams: I) {
        for stream in streams {
            if self.is_empty() {
                *self = stream;
            } else if !stream.is_empty() {
                Rc::make_mut(&mut self.trees).extend(stream.trees.iter().cloned());
            }
        }
    }
}

pub mod token_stream {
    use super::{Entry, Rc, TokenTree};
    pub use super::TokenStream;

    #[derive(Clone)]
    pub struct IntoIter(std::vec::IntoIter<Entry>);

    impl Iterator for IntoIter {
        type Item = TokenTree;
        fn next(&mut self) -> Option<TokenTree> {
            self.0.next().map(|entry| entry.tree)
        }
        fn size_hint(&self) -> (usize, Option<usize>) {
            self.0.size_hint()
        }
    }

    impl IntoIterator for TokenStream {
        type Item = TokenTree;
        type IntoIter = IntoIter;
        fn into_iter(self) -> IntoIter {
            let trees = Rc::try_unwrap(self.trees).unwrap_or_else(|shared| (*shared).clone());
            IntoIter(trees.into_iter())
        }
    }
}

// ------------------------------------------------------------------
// Places

/// A place in the source: a number that the compiler knows.
#[derive(Clone, Copy)]
pub struct Span(u32);

impl Span {
    pub fn call_site() -> Span {
        Span(call_site())
    }

    /// The same place, but a variable or a label there is the macro's own.
    pub fn mixed_site() -> Span {
        Span(mixed_site())
    }

    pub fn start(&self) -> Span {
        Span(edge(self.0, false))
    }

    pub fn end(&self) -> Span {
        Span(edge(self.0, true))
    }

    pub fn line(&self) -> usize {
        line_of(self.0)
    }

    pub fn column(&self) -> usize {
        column_of(self.0)
    }

    pub fn file(&self) -> String {
        file_of(self.0)
    }

    pub fn local_file(&self) -> Option<PathBuf> {
        is_on_disk(self.0).then(|| PathBuf::from(self.file()))
    }

    pub fn resolved_at(&self, other: Span) -> Span {
        Span(resolved_at(self.0, other.0))
    }

    pub fn located_at(&self, other: Span) -> Span {
        other.resolved_at(*self)
    }

    pub fn source_text(&self) -> Option<String> {
        source_text_of(self.0)
    }
}

impl fmt::Debug for Span {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "#0 bytes({}..{})", offset_of(self.0, false), offset_of(self.0, true))
    }
}

// ------------------------------------------------------------------
// Trees

#[derive(Clone)]
pub enum TokenTree {
    Group(Group),
    Ident(Ident),
    Punct(Punct),
    Literal(Literal),
}

impl TokenTree {
    pub fn span(&self) -> Span {
        match self {
            TokenTree::Group(it) => it.span(),
            TokenTree::Ident(it) => it.span(),
            TokenTree::Punct(it) => it.span(),
            TokenTree::Literal(it) => it.span(),
        }
    }

    pub fn set_span(&mut self, span: Span) {
        match self {
            TokenTree::Group(it) => it.set_span(span),
            TokenTree::Ident(it) => it.set_span(span),
            TokenTree::Punct(it) => it.set_span(span),
            TokenTree::Literal(it) => it.set_span(span),
        }
    }
}

impl fmt::Display for TokenTree {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            TokenTree::Group(it) => fmt::Display::fmt(it, f),
            TokenTree::Ident(it) => fmt::Display::fmt(it, f),
            TokenTree::Punct(it) => fmt::Display::fmt(it, f),
            TokenTree::Literal(it) => fmt::Display::fmt(it, f),
        }
    }
}

impl fmt::Debug for TokenTree {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            TokenTree::Group(it) => fmt::Debug::fmt(it, f),
            TokenTree::Ident(it) => fmt::Debug::fmt(it, f),
            TokenTree::Punct(it) => fmt::Debug::fmt(it, f),
            TokenTree::Literal(it) => fmt::Debug::fmt(it, f),
        }
    }
}

macro_rules! kinds_of_tree {
    ($($kind:ident)*) => {
        $(
            impl From<$kind> for TokenTree {
                fn from(it: $kind) -> TokenTree {
                    TokenTree::$kind(it)
                }
            }

            impl Extend<$kind> for TokenStream {
                fn extend<I: IntoIterator<Item = $kind>>(&mut self, all: I) {
                    for it in all {
                        self.push(TokenTree::$kind(it));
                    }
                }
            }
        )*
    };
}

kinds_of_tree!(Group Ident Punct Literal);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Delimiter {
    Parenthesis,
    Brace,
    Bracket,
    None,
}

impl Delimiter {
    fn opened_by(text: &str) -> Delimiter {
        match text {
            "(" => Delimiter::Parenthesis,
            "{" => Delimiter::Brace,
            "[" => Delimiter::Bracket,
            _ => Delimiter::None,
        }
    }

    fn brackets(self) -> (&'static str, &'static str) {
        match self {
            Delimiter::Parenthesis => ("(", ")"),
            Delimiter::Brace => ("{", "}"),
            Delimiter::Bracket => ("[", "]"),
            Delimiter::None => ("", ""),
        }
    }
}

#[derive(Clone)]
pub struct Group {
    delimiter: Delimiter,
    stream: TokenStream,
    whole: Span,
    open: Span,
    close: Span,
}

impl Group {
    pub fn new(delimiter: Delimiter, stream: TokenStream) -> Group {
        let here = Span::call_site();
        Group { delimiter, stream, whole: here, open: here, close: here }
    }

    pub fn delimiter(&self) -> Delimiter {
        self.delimiter
    }

    pub fn stream(&self) -> TokenStream {
        self.stream.clone()
    }

    pub fn span(&self) -> Span {
        self.whole
    }

    pub fn span_open(&self) -> Span {
        self.open
    }

    pub fn span_close(&self) -> Span {
        self.close
    }

    pub fn set_span(&mut self, span: Span) {
        (self.whole, self.open, self.close) = (span, span, span);
    }
}

impl fmt::Display for Group {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        fmt::Display::fmt(&TokenStream::from(TokenTree::from(self.clone())), f)
    }
}

impl fmt::Debug for Group {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Group")
            .field("delimiter", &self.delimiter)
            .field("stream", &self.stream)
            .field("span", &self.whole)
            .finish()
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Spacing {
    Joint,
    Alone,
}

#[derive(Clone)]
pub struct Punct {
    ch: char,
    spacing: Spacing,
    span: Span,
}

impl Punct {
    pub fn new(ch: char, spacing: Spacing) -> Punct {
        if !"=<>!~+-*/%^&|@.,;:#$?'".contains(ch) {
            panic!("unsupported character `{ch:?}`");
        }
        Punct { ch, spacing, span: Span::call_site() }
    }

    pub fn as_char(&self) -> char {
        self.ch
    }

    pub fn spacing(&self) -> Spacing {
        self.spacing
    }

    pub fn span(&self) -> Span {
        self.span
    }

    pub fn set_span(&mut self, span: Span) {
        self.span = span;
    }
}

impl fmt::Display for Punct {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        fmt::Display::fmt(&self.ch, f)
    }
}

impl fmt::Debug for Punct {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Punct")
            .field("ch", &self.ch)
            .field("spacing", &self.spacing)
            .field("span", &self.span)
            .finish()
    }
}

impl PartialEq<char> for Punct {
    fn eq(&self, other: &char) -> bool {
        self.ch == *other
    }
}

impl PartialEq<Punct> for char {
    fn eq(&self, other: &Punct) -> bool {
        *self == other.ch
    }
}

#[derive(Clone)]
pub struct Ident {
    name: String,
    raw: bool,
    span: Span,
}

impl Ident {
    pub fn new(string: &str, span: Span) -> Ident {
        if !is_identifier(string) {
            panic!("`{string:?}` is not a valid identifier");
        }
        Ident { name: string.to_string(), raw: false, span }
    }

    pub fn new_raw(string: &str, span: Span) -> Ident {
        let mut ident = Ident::new(string, span);
        if matches!(string, "_" | "self" | "Self" | "super" | "crate") {
            panic!("`{string}` cannot be a raw identifier");
        }
        ident.raw = true;
        ident
    }

    pub fn span(&self) -> Span {
        self.span
    }

    pub fn set_span(&mut self, span: Span) {
        self.span = span;
    }
}

impl fmt::Display for Ident {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        if self.raw {
            f.write_str("r#")?;
        }
        // (`$crate`, which is written with the crate that it is)
        f.write_str(if self.name.starts_with("$crate{") { "$crate" } else { &self.name })
    }
}

impl fmt::Debug for Ident {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Ident")
            .field("ident", &self.to_string())
            .field("span", &self.span)
            .finish()
    }
}

// ------------------------------------------------------------------
// Literals

/// A literal is its text.
#[derive(Clone)]
pub struct Literal {
    text: String,
    span: Span,
}

macro_rules! whole_numbers {
    ($($suffixed:ident $unsuffixed:ident $ty:ident)*) => {
        $(
            pub fn $suffixed(n: $ty) -> Literal {
                Literal::written(format!("{n}{}", stringify!($ty)))
            }

            pub fn $unsuffixed(n: $ty) -> Literal {
                Literal::written(n.to_string())
            }
        )*
    };
}

macro_rules! numbers_with_a_point {
    ($($suffixed:ident $unsuffixed:ident $ty:ident)*) => {
        $(
            pub fn $suffixed(n: $ty) -> Literal {
                if !n.is_finite() {
                    panic!("Invalid float literal {n}");
                }
                Literal::written(format!("{n}{}", stringify!($ty)))
            }

            pub fn $unsuffixed(n: $ty) -> Literal {
                if !n.is_finite() {
                    panic!("Invalid float literal {n}");
                }
                let mut text = n.to_string();
                if !text.contains('.') {
                    text.push_str(".0");
                }
                Literal::written(text)
            }
        )*
    };
}

/// The bytes of a literal, each as it is where it is a character of ASCII that
/// can be seen. What is not ASCII stays what it is, where it is `text`.
fn bytes_written(bytes: &[u8], quote: u8, text: bool) -> String {
    let mut out = String::new();
    let mut rest = bytes;
    while let Some(&byte) = rest.first() {
        let mut taken = 1;
        match byte {
            b'\0' => out.push_str("\\0"),
            b'\t' => out.push_str("\\t"),
            b'\n' => out.push_str("\\n"),
            b'\r' => out.push_str("\\r"),
            b'\\' => out.push_str("\\\\"),
            _ if byte == quote => {
                out.push('\\');
                out.push(byte as char);
            }
            0x20..=0x7e => out.push(byte as char),
            _ => {
                let length = match byte {
                    0xc2..=0xdf => 2,
                    0xe0..=0xef => 3,
                    0xf0..=0xf4 => 4,
                    _ => 1,
                };
                let whole = rest.get(..length).and_then(|part| std::str::from_utf8(part).ok());
                match whole {
                    Some(c) if text && length > 1 => {
                        out.push_str(c);
                        taken = length;
                    }
                    _ => out.push_str(&format!("\\x{byte:02x}")),
                }
            }
        }
        rest = &rest[taken..];
    }
    out
}

/// A character as it is in a literal with `quote` around it: the other quote
/// is not escaped.
fn character_written(c: char, quote: char, out: &mut String) {
    match c {
        '\0' => out.push_str("\\0"),
        '\'' | '"' if c != quote => out.push(c),
        _ => out.extend(c.escape_debug()),
    }
}

impl Literal {
    fn written(text: String) -> Literal {
        Literal { text, span: Span::call_site() }
    }

    whole_numbers! {
        u8_suffixed u8_unsuffixed u8
        u16_suffixed u16_unsuffixed u16
        u32_suffixed u32_unsuffixed u32
        u64_suffixed u64_unsuffixed u64
        u128_suffixed u128_unsuffixed u128
        usize_suffixed usize_unsuffixed usize
        i8_suffixed i8_unsuffixed i8
        i16_suffixed i16_unsuffixed i16
        i32_suffixed i32_unsuffixed i32
        i64_suffixed i64_unsuffixed i64
        i128_suffixed i128_unsuffixed i128
        isize_suffixed isize_unsuffixed isize
    }

    numbers_with_a_point! {
        f32_suffixed f32_unsuffixed f32
        f64_suffixed f64_unsuffixed f64
    }

    pub fn string(string: &str) -> Literal {
        let mut text = String::from("\"");
        for c in string.chars() {
            character_written(c, '"', &mut text);
        }
        text.push('"');
        Literal::written(text)
    }

    pub fn character(ch: char) -> Literal {
        let mut text = String::from("'");
        character_written(ch, '\'', &mut text);
        text.push('\'');
        Literal::written(text)
    }

    pub fn byte_character(byte: u8) -> Literal {
        Literal::written(format!("b'{}'", bytes_written(&[byte], b'\'', false)))
    }

    pub fn byte_string(bytes: &[u8]) -> Literal {
        Literal::written(format!("b\"{}\"", bytes_written(bytes, b'"', false)))
    }

    pub fn c_string(string: &std::ffi::CStr) -> Literal {
        Literal::written(format!("c\"{}\"", bytes_written(string.to_bytes(), b'"', true)))
    }

    pub fn span(&self) -> Span {
        self.span
    }

    pub fn set_span(&mut self, span: Span) {
        self.span = span;
    }

    /// Its kind as rustc names it, what is between its quotes, and its suffix.
    fn parts(&self) -> (String, &str, Option<&str>) {
        let text = self.text.as_str();
        let Some(open) = text.find(['"', '\'']) else {
            let based = text.trim_start_matches('-');
            let based = based.starts_with("0x") || based.starts_with("0b") || based.starts_with("0o");
            let suffix = text.find(|c: char| if based { "iu".contains(c) } else { "iuf".contains(c) });
            let (number, suffix) = text.split_at(suffix.unwrap_or(text.len()));
            let whole = based || !number.contains(['.', 'e', 'E']);
            let kind = if whole { "Integer" } else { "Float" };
            return (kind.to_string(), number, (!suffix.is_empty()).then_some(suffix));
        };
        let hashes = text[..open].matches('#').count();
        let close = text.rfind(['"', '\'']).unwrap_or(open);
        let suffix = &text[close + 1 + hashes..];
        let raw = text[..open].contains('r');
        let kind = match (text.as_bytes()[open], text.as_bytes()[0]) {
            (b'\'', b'b') => "Byte",
            (b'\'', _) => "Char",
            (_, b'b') => "ByteStr",
            (_, b'c') => "CStr",
            _ => "Str",
        };
        let kind = if raw { format!("{kind}Raw({hashes})") } else { kind.to_string() };
        (kind, &text[open + 1..close], (!suffix.is_empty()).then_some(suffix))
    }
}

impl FromStr for Literal {
    type Err = LexError;
    fn from_str(text: &str) -> Result<Literal, LexError> {
        let trouble = literal_trouble(text);
        if trouble.is_empty() {
            Ok(Literal::written(text.to_string()))
        } else {
            Err(LexError(trouble))
        }
    }
}

impl fmt::Display for Literal {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.text)
    }
}

impl fmt::Debug for Literal {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let (kind, symbol, suffix) = self.parts();
        f.debug_struct("Literal")
            .field("kind", &format_args!("{kind}"))
            .field("symbol", &symbol.to_string())
            .field("suffix", &suffix.map(|suffix| suffix.to_string()))
            .field("span", &self.span)
            .finish()
    }
}
