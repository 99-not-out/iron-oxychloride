// A struct around a slice or a str, made of it where it is and given back:
// by a reference, and in a box.

#[derive(Debug, PartialEq)]
#[repr(transparent)]
struct Raw {
    bytes: [u8],
}

#[repr(transparent)]
struct Name(str);

impl Raw {
    fn new<B: ?Sized + AsRef<[u8]>>(bytes: &B) -> &Raw {
        unsafe { &*(bytes.as_ref() as *const [u8] as *const Raw) }
    }
    fn new_mut(bytes: &mut [u8]) -> &mut Raw {
        unsafe { &mut *(bytes as *mut [u8] as *mut Raw) }
    }
    fn boxed(bytes: Box<[u8]>) -> Box<Raw> {
        unsafe { Box::from_raw(Box::into_raw(bytes) as _) }
    }
    fn unboxed(raw: Box<Raw>) -> Box<[u8]> {
        unsafe { Box::from_raw(Box::into_raw(raw) as _) }
    }
    fn into_vec(raw: Box<Raw>) -> Vec<u8> {
        unsafe { Box::from_raw(Box::into_raw(raw) as *mut [u8]) }.into_vec()
    }
}

impl Name {
    fn boxed(text: &str) -> Box<Name> {
        let text: Box<str> = text.into();
        unsafe { Box::from_raw(Box::into_raw(text) as *mut Name) }
    }
    fn text(self: Box<Name>) -> String {
        let text: Box<str> = unsafe { Box::from_raw(Box::into_raw(self) as *mut str) };
        text.into_string()
    }
}

impl Clone for Box<Raw> {
    fn clone(&self) -> Self {
        Raw::boxed(self.bytes.into())
    }
}

impl Default for Box<Raw> {
    fn default() -> Self {
        Raw::boxed(Box::default())
    }
}

fn main() {
    let mut row = vec![3u8, 1, 2];
    println!("{:?}", Raw::new(&row));
    Raw::new_mut(&mut row).bytes.sort();
    println!("{row:?}");

    let mut raw = Raw::boxed(row.into_boxed_slice());
    raw.bytes[0] = 9;
    let copy = raw.clone();
    raw.bytes[1] = 8;
    println!("{raw:?} {copy:?} {}", raw == copy);
    println!("{:?} {:?}", Raw::unboxed(raw), Raw::into_vec(copy));
    println!("{}", <Box<Raw>>::default().bytes.len());

    let name = Name::boxed("lintel");
    println!("{} {}", name.0.len(), name.text());
}
