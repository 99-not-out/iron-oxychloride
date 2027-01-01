//! Macros that are written with `proc_macro` and nothing else.

use proc_macro::{
    token_stream, Delimiter, Group, Ident, Literal, Punct, Spacing, Span, TokenStream, TokenTree,
};
use std::iter::{once, Peekable};

mod read;

use read::{Fields, Shape};

/// `#[derive(Pour)]`, written as text and then read. Of a field `#[pour(skip)]`
/// leaves it out, and `#[pour(name = "..")]` calls it something else.
#[proc_macro_derive(Pour, attributes(pour))]
pub fn derive_pour(input: TokenStream) -> TokenStream {
    let shape = read::shape(input);
    let bound = shape
        .types
        .iter()
        .map(|t| format!("{t}: ::ladle::Pour,"))
        .collect::<String>();
    let body = match &shape.fields {
        Some(fields) => arm("Self", &shape.name, fields),
        None => shape
            .variants
            .iter()
            .map(|(name, fields)| arm(&format!("Self::{name}"), name, fields))
            .collect(),
    };
    let (head, tail, name) = (&shape.head, &shape.tail, &shape.name);
    format!(
        "const _: () = {{
            extern crate ladle as _ladle;
            #[automatically_derived]
            impl<{head}> _ladle::Pour for {name}<{tail}> where {bound} {{
                const KIND: &'static str = {name:?};
                fn pour(&self) -> ::std::string::String {{ match self {{ {body} }} }}
            }}
        }};",
    )
    .parse()
    .unwrap()
}

fn arm(path: &str, name: &str, fields: &Fields) -> String {
    let (mut pattern, mut parts) = (String::new(), String::new());
    for (i, field) in fields.iter().enumerate() {
        pattern += &format!("{}: __f{i},", field.name);
        let skipped = field.said.iter().any(|(word, _)| word == "skip");
        if skipped {
            parts += &format!("/* {} is left out */", field.name);
            continue;
        }
        let called = field.said.iter().find(|(word, _)| word == "name");
        let called = match called {
            Some((_, text)) => text.clone(),
            None => format!("{:?}", field.name),
        };
        parts += &format!("({called}, _ladle::Pour::pour(__f{i})),");
    }
    format!("{path} {{ {pattern} }} => _ladle::hidden::together({name:?}, &[{parts}]),")
}

/// `#[derive(Maker)]` makes another struct, with a function for each field:
/// tree by tree, each name where the program wrote it.
#[proc_macro_derive(Maker)]
pub fn derive_maker(input: TokenStream) -> TokenStream {
    let Shape { name, fields, .. } = read::shape(input);
    let maker = TokenTree::Ident(Ident::new(&format!("{name}Maker"), Span::call_site()));
    let (mut slots, mut methods, mut made) = <(TokenStream, TokenStream, TokenStream)>::default();
    for field in fields.expect("a struct") {
        let it = TokenTree::Ident(Ident::new(&field.name, field.span));
        let ty = field.ty;
        slots.extend([it.clone(), sign(':')]);
        slots.extend("::std::option::Option<".parse::<TokenStream>());
        slots.extend(ty.clone());
        slots.extend([sign('>'), sign(',')]);
        methods.extend("pub fn".parse::<TokenStream>());
        methods.extend(once(it.clone()));
        let mut given: TokenStream = "mut self, value:".parse().unwrap();
        given.extend(ty);
        methods.extend(once(within(Delimiter::Parenthesis, given)));
        methods.extend("-> Self".parse::<TokenStream>());
        let mut set: TokenStream = "self.".parse().unwrap();
        set.extend(once(it.clone()));
        set.extend("= ::std::option::Option::Some(value); self".parse::<TokenStream>());
        methods.extend(once(within(Delimiter::Brace, set)));
        made.extend([it.clone(), sign(':')]);
        made.extend("self.".parse::<TokenStream>());
        made.extend(once(it));
        made.extend(format!(".expect(\"no {}\"),", field.name).parse::<TokenStream>());
    }
    let mut out: TokenStream = "#[derive(Default)] pub struct".parse().unwrap();
    out.extend([maker.clone(), within(Delimiter::Brace, slots)]);
    out.extend([word("impl"), maker]);
    methods.extend(format!("pub fn make(self) -> {name}").parse::<TokenStream>());
    let mut whole = TokenStream::from(word(&name));
    whole.extend(once(within(Delimiter::Brace, made)));
    methods.extend(once(within(Delimiter::Brace, whole)));
    out.extend(once(within(Delimiter::Brace, methods)));
    out
}

fn sign(c: char) -> TokenTree {
    TokenTree::Punct(Punct::new(c, Spacing::Alone))
}

fn word(text: &str) -> TokenTree {
    TokenTree::Ident(Ident::new(text, Span::call_site()))
}

fn within(delimiter: Delimiter, stream: TokenStream) -> TokenTree {
    TokenTree::Group(Group::new(delimiter, stream))
}

/// `#[noted("..")]` on a function: it says so each time that it is called.
#[proc_macro_attribute]
pub fn noted(said: TokenStream, item: TokenStream) -> TokenStream {
    let said = match said.into_iter().next() {
        Some(TokenTree::Literal(text)) => text,
        _ => Literal::string("called"),
    };
    let mut name = None;
    let mut trees: Vec<TokenTree> = item.into_iter().collect();
    for pair in trees.windows(2) {
        if let [TokenTree::Ident(f), TokenTree::Ident(called)] = pair {
            if f.to_string() == "fn" {
                name = Some(called.to_string());
            }
        }
    }
    let name = name.expect("`noted` is for functions");
    if let Some(TokenTree::Group(body)) = trees.pop() {
        let mut inside: TokenStream = format!("println!(\"{name}: {{}}\", {said});")
            .parse()
            .unwrap();
        inside.extend(body.stream());
        let mut again = Group::new(body.delimiter(), inside);
        again.set_span(body.span());
        trees.push(again.into());
    }
    trees.into_iter().collect()
}

/// `#[weighed]` on a struct gives it one more field.
#[proc_macro_attribute]
pub fn weighed(_: TokenStream, item: TokenStream) -> TokenStream {
    item.into_iter()
        .map(|tree| match tree {
            TokenTree::Group(g) if g.delimiter() == Delimiter::Brace => {
                let mut inside = g.stream();
                inside.extend("pub weight: u32,".parse::<TokenStream>());
                within(Delimiter::Brace, inside)
            }
            other => other,
        })
        .collect()
}

/// `#[kept(..)]` leaves what it is on as it is.
#[proc_macro_attribute]
pub fn kept(_: TokenStream, item: TokenStream) -> TokenStream {
    item
}

/// `total!(a, b, c)`: an expression.
#[proc_macro]
pub fn total(input: TokenStream) -> TokenStream {
    let mut out: TokenStream = "0".parse().unwrap();
    for part in split(input) {
        out.extend(once(sign('+')));
        out.extend(once(within(Delimiter::Parenthesis, part)));
    }
    out
}

/// `ores! { Iron = 7, Tin = 3 }`: items.
#[proc_macro]
pub fn ores(input: TokenStream) -> TokenStream {
    let mut out = String::new();
    let mut names = Vec::new();
    for ore in split(input) {
        let mut ore = ore.into_iter();
        let (name, _, weight) = (ore.next().unwrap(), ore.next(), ore.next().unwrap());
        out += &format!("pub struct {name}; impl {name} {{ pub const WEIGHT: u32 = {weight}; }}");
        names.push(name.to_string());
    }
    out += &format!("pub const ORES: [&str; {}] = {names:?};", names.len());
    out.parse().unwrap()
}

/// `row_of!(u8)`: a type. `any_of!(1, 2)`: a pattern.
#[proc_macro]
pub fn row_of(input: TokenStream) -> TokenStream {
    format!("[{input}; 3]").parse().unwrap()
}

#[proc_macro]
pub fn any_of(input: TokenStream) -> TokenStream {
    let all: Vec<String> = split(input).iter().map(|part| part.to_string()).collect();
    all.join("|").parse().unwrap()
}

/// `let_both!(a, b = 3)`: statements.
#[proc_macro]
pub fn let_both(input: TokenStream) -> TokenStream {
    let mut input = input.into_iter();
    let a = input.next().unwrap();
    input.next();
    let b = input.next().unwrap();
    input.next();
    let value: TokenStream = input.collect();
    format!("let {a} = {value}; let {b} = {a} + ::mould::total!({value}, 1);")
        .parse()
        .unwrap()
}

/// `twice!(n + 1)`: a block with a variable `n` of its own. That is not the
/// caller's `n`. But `offset`, which is a function there, is the caller's.
#[proc_macro]
pub fn twice(input: TokenStream) -> TokenStream {
    let own = |name: &str| TokenTree::from(Ident::new(name, Span::mixed_site()));
    let text = |text: &str| text.parse::<TokenStream>().unwrap();
    let mut out = text("let");
    out.extend([own("n"), sign('=')]);
    out.extend(once(within(Delimiter::Parenthesis, input)));
    out.extend([sign(';'), own("offset")]);
    out.extend(once(within(Delimiter::Parenthesis, own("n").into())));
    out.extend([sign('+'), own("n")]);
    within(Delimiter::Brace, out).into()
}

/// The package that is being compiled, as cargo tells a macro.
#[proc_macro]
pub fn package(_: TokenStream) -> TokenStream {
    let name = std::env::var("CARGO_PKG_NAME").unwrap();
    let here = std::env::vars().any(|(key, value)| key == "CARGO_PKG_NAME" && value == name);
    let root = std::env::var("CARGO_MANIFEST_DIR").unwrap();
    let there = std::path::Path::new(&root).join("Cargo.toml").is_file();
    format!("({name:?}, {here}, {there})").parse().unwrap()
}

fn split(input: TokenStream) -> Vec<TokenStream> {
    let mut parts = vec![];
    let mut input: Peekable<token_stream::IntoIter> = input.into_iter().peekable();
    while input.peek().is_some() {
        parts.push(
            input
                .by_ref()
                .take_while(|tree| !matches!(tree, TokenTree::Punct(p) if *p == ','))
                .collect(),
        );
    }
    parts
}
