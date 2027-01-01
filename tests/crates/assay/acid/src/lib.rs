//! Macros that say what they were given, and macros that go wrong.

extern crate proc_macro;

use proc_macro::{Delimiter, Group, Ident, Literal, Punct, Spacing, Span, TokenStream, TokenTree};

mod made;

/// Every tree of a stream on a line of its own, with where it is.
fn listed(stream: TokenStream, depth: usize, out: &mut String) {
    for tree in stream {
        let at = tree.span().start();
        out.push_str(&"  ".repeat(depth));
        match &tree {
            TokenTree::Group(g) => out.push_str(&format!("{:?}", g.delimiter())),
            TokenTree::Ident(i) => out.push_str(&format!("name {i}")),
            TokenTree::Punct(p) => out.push_str(&format!("{:?} {:?}", p.as_char(), p.spacing())),
            TokenTree::Literal(l) => out.push_str(&format!("literal {l}")),
        }
        // (where what a `macro_rules!` matched begins is a matter of taste)
        if !matches!(&tree, TokenTree::Group(g) if g.delimiter() == Delimiter::None) {
            out.push_str(&format!(" {}:{}", at.line(), at.column()));
        }
        if let TokenTree::Group(g) = &tree {
            let (open, close) = (g.span_open(), g.span_close().end());
            if g.delimiter() != Delimiter::None {
                out.push_str(&format!(" to {}:{}", close.line(), close.column()));
                assert_eq!(open.start().column(), at.column());
            }
            out.push('\n');
            listed(g.stream(), depth + 1, out);
        } else {
            out.push_str(&format!(" {:?}\n", tree.span().source_text().unwrap_or_default()));
        }
    }
}

fn constant(name: &str, text: &str) -> TokenStream {
    format!("pub const {name}: &str = {text:?};").parse().unwrap()
}

fn text(text: &str) -> TokenStream {
    TokenTree::Literal(Literal::string(text)).into()
}

#[proc_macro]
pub fn list(input: TokenStream) -> TokenStream {
    let mut out = String::new();
    listed(input, 0, &mut out);
    text(&out)
}

/// What it was given, printed; and the same put together again of its trees.
#[proc_macro]
pub fn print(input: TokenStream) -> TokenStream {
    let again: TokenStream = input.clone().into_iter().collect();
    text(&format!("{input} | {again}"))
}

#[proc_macro_derive(Listed, attributes(acid, r#type))]
pub fn derive_listed(input: TokenStream) -> TokenStream {
    let mut out = String::new();
    listed(input, 0, &mut out);
    constant("LISTED", &out)
}

/// A stream as text, without the lines that a long one is broken into: where
/// those end is no part of what Rust promises.
fn in_a_line(stream: &TokenStream) -> String {
    stream.to_string().split_whitespace().collect::<Vec<_>>().join(" ")
}

#[proc_macro_derive(Printed, attributes(acid))]
pub fn derive_printed(input: TokenStream) -> TokenStream {
    constant("PRINTED", &in_a_line(&input))
}

#[proc_macro_attribute]
pub fn printed(given: TokenStream, item: TokenStream) -> TokenStream {
    let text = format!("[{given}] [{}]", in_a_line(&item));
    let mut out = item;
    out.extend(constant("GIVEN", &text));
    out
}

/// What can be made with the functions of the crate, and how it is shown.
#[proc_macro]
pub fn all_that_is_made(_: TokenStream) -> TokenStream {
    text(&made::all())
}

#[proc_macro_derive(Panics)]
pub fn derive_panics(input: TokenStream) -> TokenStream {
    panic!("{} trees are too many", input.into_iter().count())
}

#[proc_macro_attribute]
pub fn panics(_: TokenStream, _: TokenStream) -> TokenStream {
    panic!("no such luck")
}

#[proc_macro]
pub fn panic_now(input: TokenStream) -> TokenStream {
    let first: Option<TokenTree> = input.into_iter().next();
    first.expect("nothing was given").into()
}

/// Says `compile_error!` at the name of the struct.
#[proc_macro_derive(Refused)]
pub fn derive_refused(input: TokenStream) -> TokenStream {
    let name = input.into_iter().nth(1).unwrap().span();
    let mut out: Vec<TokenTree> = vec![
        Ident::new("compile_error", name).into(),
        Punct::new('!', Spacing::Alone).into(),
        Group::new(Delimiter::Brace, text("this is no name for \"it\"")).into(),
    ];
    out.iter_mut().for_each(|tree| tree.set_span(name));
    out.into_iter().collect()
}

/// A function with a mistake in it, at the last name that it was given.
#[proc_macro]
pub fn mistaken(input: TokenStream) -> TokenStream {
    let last = input.into_iter().last().unwrap();
    let mut out: TokenStream = "fn mistaken() -> u32".parse().unwrap();
    let body = Group::new(Delimiter::Brace, last.into());
    out.extend([TokenTree::Group(body)]);
    out
}

#[proc_macro_derive(Mistaken)]
pub fn derive_mistaken(_: TokenStream) -> TokenStream {
    "const _: u8 = nowhere;".parse().unwrap()
}

#[proc_macro_derive(Unread)]
pub fn derive_unread(_: TokenStream) -> TokenStream {
    "struct ;".parse().unwrap()
}

#[proc_macro]
pub fn same(input: TokenStream) -> TokenStream {
    input
}

/// Twice what it was given: as it is, or with a `Group` around it that has no
/// brackets, which may be at the place of the first tree.
#[proc_macro]
pub fn twice(input: TokenStream) -> TokenStream {
    let mut trees = input.into_iter().peekable();
    let mut out = TokenStream::new();
    let how = trees.next().unwrap().to_string();
    let place = trees.peek().unwrap().span();
    let rest: TokenStream = trees.collect();
    let mut group = Group::new(Delimiter::None, rest.clone());
    if how == "placed" {
        group.set_span(place);
    }
    if how == "bare" {
        out.extend(rest);
    } else {
        out.extend([group]);
    }
    out.extend("* 2".parse::<TokenStream>());
    out
}

#[proc_macro_attribute]
pub fn same_item(_: TokenStream, item: TokenStream) -> TokenStream {
    let _ = Span::call_site();
    item
}

/// A method that adds the fields up: each at the place of its type.
#[proc_macro_derive(Summed)]
pub fn derive_summed(input: TokenStream) -> TokenStream {
    let trees: Vec<TokenTree> = input.into_iter().collect();
    let Some(TokenTree::Group(fields)) = trees.last() else { panic!("no fields") };
    let fields: Vec<TokenTree> = fields.stream().into_iter().collect();
    let mut sum: TokenStream = "0".parse().unwrap();
    for field in fields.split(|tree| matches!(tree, TokenTree::Punct(p) if p.as_char() == ',')) {
        if let [name, _, ty] = field {
            let add: TokenStream = "+ self.".parse().unwrap();
            sum.extend(add.into_iter().map(|mut tree| {
                tree.set_span(ty.span());
                tree
            }));
            sum.extend([name.clone()]);
        }
    }
    let head = format!("impl {} {{ fn sum(&self) -> u32 }}", trees[1]);
    let mut head: Vec<TokenTree> = head.parse::<TokenStream>().unwrap().into_iter().collect();
    let Some(TokenTree::Group(body)) = head.pop() else { unreachable!() };
    let mut body = body.stream();
    body.extend([TokenTree::Group(Group::new(Delimiter::Brace, sum))]);
    head.push(Group::new(Delimiter::Brace, body).into());
    head.into_iter().collect()
}
