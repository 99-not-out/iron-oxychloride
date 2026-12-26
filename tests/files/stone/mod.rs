// The imposing stone: declared before the type case, whose macros it calls.

pub fn locked_up(word: &str) -> String {
    format!("{}{}{}", crate::quad!(), word, crate::quad!())
}
