// std::primitive: the types of the language itself, by a path. Each is what
// its name is with no path at all, which a program can write where it has
// called something of its own by one of these names.

#[lisp = "bool"] pub struct bool;
#[lisp = "char"] pub struct char;
#[lisp = "f32"] pub struct f32;
#[lisp = "f64"] pub struct f64;
#[lisp = "i8"] pub struct i8;
#[lisp = "i16"] pub struct i16;
#[lisp = "i32"] pub struct i32;
#[lisp = "i64"] pub struct i64;
#[lisp = "i128"] pub struct i128;
#[lisp = "isize"] pub struct isize;
#[lisp = "str"] pub struct str;
#[lisp = "u8"] pub struct u8;
#[lisp = "u16"] pub struct u16;
#[lisp = "u32"] pub struct u32;
#[lisp = "u64"] pub struct u64;
#[lisp = "u128"] pub struct u128;
#[lisp = "usize"] pub struct usize;

// What a bool has of its own.
impl bool {
    // the value, where it is true
    pub fn then_some<T>(self, value: T) -> Option<T>;
    // what `make` makes, where it is true: and it is not asked where it is not
    pub fn then<T, F: FnOnce() -> T>(self, make: F) -> Option<T>;
    // nothing, or the error where it is false
    pub fn ok_or<E>(self, error: E) -> Result<(), E> { if self { Ok(()) } else { Err(error) } }
    pub fn ok_or_else<E, F: FnOnce() -> E>(self, make: F) -> Result<(), E> {
        if self { Ok(()) } else { Err(make()) }
    }
    pub fn toggle(&mut self) { *self = !*self; }
}
