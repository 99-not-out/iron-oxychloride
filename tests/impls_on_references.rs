// Traits of the library's, for a reference to a type of the program's and for
// one of the library's own: what compares, orders and is there by default.

use std::borrow::Cow;
use std::cmp::Ordering;

// Text that need not be Unicode: its bytes.
#[derive(Clone, Debug, Eq)]
struct Raw {
    bytes: Vec<u8>,
}

impl Raw {
    fn new(text: &str) -> Raw {
        Raw {
            bytes: text.as_bytes().to_vec(),
        }
    }
    fn as_bytes(&self) -> &[u8] {
        &self.bytes
    }
}

impl PartialEq for Raw {
    fn eq(&self, other: &Raw) -> bool {
        self.as_bytes() == other.as_bytes()
    }
}

// each way, as such crates write it
macro_rules! compared {
    ($one:ty, $other:ty) => {
        impl<'a> PartialEq<$other> for $one {
            fn eq(&self, other: &$other) -> bool {
                let other: &[u8] = other.as_ref();
                PartialEq::eq(self.as_bytes(), other)
            }
        }

        impl<'a> PartialEq<$one> for $other {
            fn eq(&self, other: &$one) -> bool {
                let this: &[u8] = self.as_ref();
                PartialEq::eq(this, other.as_bytes())
            }
        }

        impl<'a> PartialOrd<$other> for $one {
            fn partial_cmp(&self, other: &$other) -> Option<Ordering> {
                let other: &[u8] = other.as_ref();
                PartialOrd::partial_cmp(self.as_bytes(), other)
            }
        }

        impl<'a> PartialOrd<$one> for $other {
            fn partial_cmp(&self, other: &$one) -> Option<Ordering> {
                let this: &[u8] = self.as_ref();
                PartialOrd::partial_cmp(this, other.as_bytes())
            }
        }
    };
}

compared!(Raw, [u8]);
compared!(Raw, &'a [u8]);
compared!(Raw, str);
compared!(Raw, &'a str);
compared!(Raw, String);
compared!(Raw, Vec<u8>);

impl<'a, const N: usize> PartialEq<&'a [u8; N]> for Raw {
    fn eq(&self, other: &&'a [u8; N]) -> bool {
        self.as_bytes() == &other[..]
    }
}

impl<'a, const N: usize> PartialEq<Raw> for &'a [u8; N] {
    fn eq(&self, other: &Raw) -> bool {
        &self[..] == other.as_bytes()
    }
}

impl<'a> PartialEq<Cow<'a, str>> for &'a Raw {
    fn eq(&self, other: &Cow<'a, str>) -> bool {
        PartialEq::eq(self.as_bytes(), other.as_bytes())
    }
}

impl<'a> PartialEq<Cow<'a, Raw>> for &'a Raw {
    fn eq(&self, other: &Cow<'a, Raw>) -> bool {
        PartialEq::eq(self.as_bytes(), other.as_bytes())
    }
}

impl<'a> PartialEq<&'a Raw> for Cow<'a, Raw> {
    fn eq(&self, other: &&'a Raw) -> bool {
        PartialEq::eq(self.as_bytes(), other.as_bytes())
    }
}

// A value that may be any of several things.
#[derive(Debug, PartialEq)]
enum Value {
    Nothing,
    Number(i64),
    Text(String),
}

impl Default for &Value {
    fn default() -> Self {
        const NOTHING: Value = Value::Nothing;
        &NOTHING
    }
}

impl PartialEq<Value> for &str {
    fn eq(&self, other: &Value) -> bool {
        matches!(other, Value::Text(text) if text == *self)
    }
}

impl PartialEq<&str> for Value {
    fn eq(&self, other: &&str) -> bool {
        *other == *self
    }
}

macro_rules! numbers {
    ($($ty:ty)*) => {$(
        impl PartialEq<$ty> for Value {
            fn eq(&self, other: &$ty) -> bool {
                *self == Value::Number(*other as i64)
            }
        }

        impl<'a> PartialEq<$ty> for &'a Value {
            fn eq(&self, other: &$ty) -> bool {
                **self == Value::Number(*other as i64)
            }
        }

        impl<'a> PartialEq<$ty> for &'a mut Value {
            fn eq(&self, other: &$ty) -> bool {
                **self == Value::Number(*other as i64)
            }
        }
    )*};
}

numbers!(i32 u8 i64);

// What is there when a thing was not found.
struct Table {
    values: Vec<(&'static str, Value)>,
}

impl Table {
    fn get(&self, name: &str) -> &Value {
        self.values
            .iter()
            .find(|(known, _)| *known == name)
            .map(|(_, value)| value)
            .unwrap_or_default()
    }
}

fn same<A: PartialEq<B> + ?Sized, B: ?Sized>(a: &A, b: &B) -> bool {
    a == b
}

fn main() {
    let raw = Raw::new("plain");
    let (text, bytes): (&str, &[u8]) = ("plain", b"plain");
    println!("{} {} {}", raw == *text, raw == text, text == raw);
    println!("{} {} {}", raw == *bytes, raw == bytes, bytes == raw);
    println!("{} {}", raw == text.to_string(), bytes.to_vec() == raw);
    println!("{} {}", raw == b"plain", b"other" == raw);
    println!("{} {}", raw != "other", "other" != raw);
    println!(
        "{} {} {}",
        raw < "plane",
        "plane" > raw,
        raw > *b"place".as_slice()
    );
    println!("{:?} {:?}", raw.partial_cmp("plain"), "z".partial_cmp(&raw));
    println!(
        "{} {}",
        &raw == Cow::Borrowed("plain"),
        &raw == Cow::Owned::<str>("x".to_string())
    );
    let (lent, owned) = (Cow::Borrowed(&raw), Cow::<Raw>::Owned(Raw::new("own")));
    println!("{} {}", &raw == lent, owned == &raw);
    println!("{} {}", same(&raw, "plain"), same(&"plain", &raw));
    println!("{}", same::<[u8], [u8]>(b"ab", b"ab"));
    println!(
        "{}",
        ["plain", "other"]
            .iter()
            .filter(|word| **word == raw)
            .count()
    );

    let table = Table {
        values: vec![
            ("size", Value::Number(3)),
            ("name", Value::Text("box".to_string())),
        ],
    };
    println!("{:?} {:?}", table.get("size"), table.get("weight"));
    println!("{} {}", table.get("size") == 3, table.get("size") == 4u8);
    println!(
        "{} {}",
        "box" == *table.get("name"),
        *table.get("name") == "bag"
    );
    let mut value = Value::Number(9);
    println!("{}", &mut value == 9i64);
    value = Value::Nothing;
    println!("{}", &mut value == 9i64);
    let none: &Value = Default::default();
    println!("{none:?} {}", *none == *<&Value>::default());
    println!("{:?}", Option::<&Value>::None.unwrap_or_default());
}
