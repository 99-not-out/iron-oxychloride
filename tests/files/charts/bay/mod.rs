mod shoal;
#[path = "inner/rock.rs"]
mod rock;

pub fn describe() -> String {
    format!("{}; {}", shoal::describe(), rock::describe())
}
