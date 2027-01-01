//! What is wrong with who owns what, in what a macro wrote.

acid::same! {
    fn twice(text: String) -> usize {
        drop(text);
        text.len()
    }
}

#[acid::same_item]
fn counted(row: Vec<u8>) -> usize {
    let counted = row.into_iter().count();
    counted + row.len()
}

fn main() {
    let text = String::new();
    let moved = text;
    println!("{}", acid::same!(text.len() + moved.len()));
}
