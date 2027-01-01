//! As much of a struct or an enum as the derives here ask for.

use proc_macro::{Delimiter, Span, TokenStream, TokenTree};

pub struct Field {
    pub name: String,
    pub span: Span,
    pub ty: TokenStream,
    /// What `#[pour(..)]` says of it: a word, and what is after its `=`.
    pub said: Vec<(String, String)>,
}

pub type Fields = Vec<Field>;

#[derive(Default)]
pub struct Shape {
    pub name: String,
    /// The parameters, as they are declared and as they are passed on.
    pub head: String,
    pub tail: String,
    /// Those that are types.
    pub types: Vec<String>,
    pub fields: Option<Fields>,
    pub variants: Vec<(String, Fields)>,
}

fn is(tree: &TokenTree, c: char) -> bool {
    matches!(tree, TokenTree::Punct(p) if p.as_char() == c)
}

/// The parts of `input` between its commas, but for those inside `<` and `>`.
fn parts(input: TokenStream) -> Vec<Vec<TokenTree>> {
    let (mut all, mut part, mut depth) = (vec![], vec![], 0);
    for tree in input {
        match &tree {
            TokenTree::Punct(p) => match p.as_char() {
                '<' => depth += 1,
                '>' => depth -= 1,
                ',' if depth == 0 => {
                    all.push(std::mem::take(&mut part));
                    continue;
                }
                _ => {}
            },
            _ => {}
        }
        part.push(tree);
    }
    if !part.is_empty() {
        all.push(part);
    }
    all
}

/// What stands before a field, taken off it: what its `#[pour(..)]`s say.
fn attributes(part: &mut Vec<TokenTree>) -> Vec<(String, String)> {
    let mut said = vec![];
    while part.first().is_some_and(|tree| is(tree, '#')) {
        part.remove(0);
        let TokenTree::Group(attribute) = part.remove(0) else {
            panic!("`#` and no brackets")
        };
        let mut words = attribute.stream().into_iter();
        if words.next().unwrap().to_string() != "pour" {
            continue;
        }
        if let Some(TokenTree::Group(inside)) = words.next() {
            for one in parts(inside.stream()) {
                let value = one.iter().skip(2).map(|tree| tree.to_string()).collect();
                said.push((one[0].to_string(), value));
            }
        }
    }
    said
}

fn fields(input: TokenStream, named: bool) -> Fields {
    let mut all = vec![];
    for mut part in parts(input) {
        let said = attributes(&mut part);
        if matches!(&part[0], TokenTree::Ident(i) if i.to_string() == "pub") {
            part.remove(0);
            if matches!(&part[0], TokenTree::Group(g) if g.delimiter() == Delimiter::Parenthesis) {
                part.remove(0);
            }
        }
        let span = part[0].span();
        let name = if named {
            let name = part.remove(0).to_string();
            part.remove(0);
            name
        } else {
            all.len().to_string()
        };
        let ty = part.into_iter().collect();
        all.push(Field {
            name,
            span,
            ty,
            said,
        });
    }
    all
}

pub fn shape(input: TokenStream) -> Shape {
    let mut shape = Shape::default();
    let mut input = input.into_iter().peekable();
    let mut kind = String::new();
    while let Some(tree) = input.next() {
        match tree {
            TokenTree::Ident(word) => {
                let word = word.to_string();
                if word == "struct" || word == "enum" {
                    kind = word;
                    shape.name = input.next().expect("a name").to_string();
                }
            }
            TokenTree::Punct(p) if p == '<' => {
                let mut depth = 1;
                let inside = input.by_ref().take_while(|tree| {
                    depth += is(tree, '<') as i32 - is(tree, '>') as i32;
                    depth > 0
                });
                for parameter in parts(inside.collect()) {
                    let lifetime = is(&parameter[0], '\'');
                    let end = parameter.iter().position(|tree| is(tree, ':'));
                    let name = &parameter[..end.unwrap_or(parameter.len())];
                    let name: String = name.iter().map(|tree| tree.to_string()).collect();
                    let whole: TokenStream = parameter.iter().cloned().collect();
                    shape.head += &format!("{whole},");
                    shape.tail += &format!("{name},");
                    if !lifetime {
                        shape.types.push(name);
                    }
                }
            }
            TokenTree::Group(g) => match (kind.as_str(), g.delimiter()) {
                ("struct", d) => shape.fields = Some(fields(g.stream(), d == Delimiter::Brace)),
                ("enum", _) => {
                    for mut variant in parts(g.stream()) {
                        attributes(&mut variant);
                        let inside = match variant.get(1) {
                            Some(TokenTree::Group(g)) => {
                                fields(g.stream(), g.delimiter() == Delimiter::Brace)
                            }
                            _ => vec![],
                        };
                        shape.variants.push((variant[0].to_string(), inside));
                    }
                }
                _ => {}
            },
            _ => {}
        }
    }
    if kind == "struct" && shape.fields.is_none() {
        shape.fields = Some(vec![]);
    }
    shape
}
