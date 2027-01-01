// Text that C could read: bytes of which none is 0, and a 0 after them. There
// is no C here to hand it to, but a program that builds it, prints it, or has
// an `impl` for it is the same program.
use std::collections::HashMap;
use std::error::Error;
use std::ffi::{CStr, CString, NulError};
use std::mem::{size_of, size_of_val};
use std::rc::Rc;
use std::sync::Arc;

trait Flag {
    fn hoist(&self) -> String;
}

impl Flag for CStr {
    fn hoist(&self) -> String {
        format!("lent {:?}", self)
    }
}

impl Flag for CString {
    fn hoist(&self) -> String {
        format!("own {:?}", self)
    }
}

const PORT: &CStr = c"port";
static STARBOARD: &CStr = cr#"star"board\n"#;

macro_rules! first_of {
    ($first:literal $(, $rest:literal)*) => {
        $first
    };
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Hash, PartialOrd, Ord)]
struct Label {
    text: CString,
    size: u8,
}

fn joined(parts: &[&str]) -> Result<CString, NulError> {
    CString::new(parts.concat())
}

fn length(text: &CStr) -> usize {
    text.count_bytes()
}

fn owned(bytes: Vec<u8>) -> Result<String, Box<dyn Error>> {
    Ok(CString::new(bytes)?.into_string()?)
}

fn main() {
    println!("{PORT:?} {STARBOARD:?} {:?}", first_of!(c"a", c"b"));
    println!("{}", stringify!(c"tab\t" cr"raw"));
    println!("{:?}", c"é\xff\x01 'quoted' \"twice\"\t\u{2603}");
    println!("{:?} {:?}", PORT.to_bytes(), PORT.to_bytes_with_nul());
    println!("{} {}", c"".is_empty(), length(c"seven b"));
    println!("{:?} {:?}", PORT.to_str(), c"\xe9t\xe9".to_str());
    println!("{}", c"\xe9t\xe9".to_string_lossy());

    let whole = joined(&["cast", " ", "off"]).unwrap();
    println!(
        "{} {} {:?}",
        length(&whole),
        whole.hoist(),
        whole.as_bytes()
    );
    println!("{} {}", whole.as_c_str().hoist(), whole == *c"cast off");
    let error = joined(&["cast", "\0", "off"]).unwrap_err();
    println!("{error}; {} {error:?}", error.nul_position());
    println!("{:?}", String::from_utf8(error.into_vec()));

    for bytes in [&b"ends\0"[..], b"two\0ends\0", b"none"] {
        match CStr::from_bytes_with_nul(bytes) {
            Ok(text) => print!("{text:?}; "),
            Err(error) => print!("{error}, {error:?}; "),
        }
        match CStr::from_bytes_until_nul(bytes) {
            Ok(text) => println!("{text:?}"),
            Err(error) => println!("{error}, {error:?}"),
        }
    }
    for bytes in [vec![b'o', b'k'], vec![b'o', 0], vec![0xc3, b'k']] {
        match owned(bytes) {
            Ok(text) => println!("{text}"),
            Err(error) => println!("{error}"),
        }
    }
    println!("{:#?}", CString::new([200]).unwrap().into_string());

    let mut sizes = HashMap::new();
    sizes.insert(c"mast".to_owned(), 30);
    sizes.insert(CString::from(c"boom"), 12);
    println!("{:?} {:?}", sizes.get(c"mast"), sizes.get(c"keel"));
    let mut names: Vec<CString> = sizes.into_keys().collect();
    names.sort();
    println!("{names:?} {}", names[0] < names[1]);
    println!("{:?}", Label::default());
    let label = Label {
        text: names.remove(0),
        size: 2,
    };
    println!("{:?} {}", label, label.clone() == label);

    let boxed: Box<CStr> = PORT.into();
    let counted: Rc<CStr> = Rc::from(boxed.clone());
    let shared: Arc<CStr> = CString::from(boxed).into();
    println!("{counted:?} {shared:?} {}", Rc::strong_count(&counted));
    println!("{} {}", size_of_val(PORT), size_of::<Option<CString>>());
    println!("{:?}", label.text.into_bytes_with_nul());
}
