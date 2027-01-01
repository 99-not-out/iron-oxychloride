//! A trait, and the derive of the same name handed on beside it.

pub use mould::Pour;

/// What can be poured out as text.
pub trait Pour {
    const KIND: &'static str;
    fn pour(&self) -> String;
}

impl Pour for u32 {
    const KIND: &'static str = "number";
    fn pour(&self) -> String {
        format!("{self}kg")
    }
}

impl Pour for String {
    const KIND: &'static str = "text";
    fn pour(&self) -> String {
        format!("<{self}>")
    }
}

impl<T: Pour + ?Sized> Pour for &T {
    const KIND: &'static str = T::KIND;
    fn pour(&self) -> String {
        (**self).pour()
    }
}

impl<T: Pour> Pour for Vec<T> {
    const KIND: &'static str = "several";
    fn pour(&self) -> String {
        let all: Vec<String> = self.iter().map(Pour::pour).collect();
        format!("[{}]", all.join(" "))
    }
}

pub mod hidden {
    pub fn together(name: &str, parts: &[(&str, String)]) -> String {
        let parts: Vec<String> = parts.iter().map(|(k, v)| format!("{k}={v}")).collect();
        format!("{name}({})", parts.join(", "))
    }
}
