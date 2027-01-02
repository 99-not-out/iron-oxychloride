// edition:2024
// What the pattern of an arm takes is taken once the condition has held: so
// nothing of it can be lent any more to what a `let` of the condition bound.

struct Crate {
    label: Option<(u8, String)>,
}

fn opened(text: Option<String>) -> String {
    match text {
        Some(text) if let Some(first) = text.get(0..1) => first.to_string(),
        _ => String::new(),
    }
}

fn labelled(one: Crate) -> usize {
    match one.label {
        Some((_, text)) if let Some(label) = Some(&text) => label.len(),
        _ => 0,
    }
}

fn whole(text: String) -> String {
    match text {
        text if let Some(rest) = text.strip_prefix(':') => rest.to_string(),
        text => text,
    }
}

// (a number that was worked out from it is not lent)
fn counted(text: Option<String>) -> usize {
    match text {
        Some(text) if let Some(n) = text.len().checked_sub(1) => n + text.capacity().min(1),
        _ => 0,
    }
}

fn main() {
    println!("{}", opened(None).len() + counted(None));
    println!("{}", labelled(Crate { label: None }));
    println!("{}", whole(String::new()));
}
