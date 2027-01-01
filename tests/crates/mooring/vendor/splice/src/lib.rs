//! `#[derive(Splice)]`: `spliced()`, what the fields of a struct come to.

use proc_macro::{Delimiter, TokenStream, TokenTree};

fn laid(length: f64) -> fibre::Twist {
    fibre::twist(length / 2.0)
}

#[proc_macro_derive(Splice)]
pub fn splice(item: TokenStream) -> TokenStream {
    let mut name = String::new();
    let mut fields = Vec::new();
    let mut tokens = item.into_iter();
    while let Some(token) = tokens.next() {
        match token {
            TokenTree::Ident(word) if word.to_string() == "struct" => {
                name = tokens.next().unwrap().to_string();
            }
            TokenTree::Group(group) if group.delimiter() == Delimiter::Brace => {
                fields = fibre::names(&group.stream().to_string());
            }
            _ => {}
        }
    }
    let sum: Vec<String> = fields.iter().map(|field| format!("self.{field}")).collect();
    format!(
        "impl {name} {{ fn spliced(&self) -> u32 {{ {} }} }}",
        sum.join(laid(fields.len() as f64 * 2.0).between)
    )
    .parse()
    .unwrap()
}
