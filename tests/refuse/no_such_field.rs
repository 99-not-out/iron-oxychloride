// A field that is not there, on what is there and on all that it derefs to;
// and a `*` of what points at nothing.
use std::ops::Deref;
use std::rc::Rc;

struct Inner {
    depth: u8,
}

struct Outer {
    inner: Inner,
}

impl Outer {
    fn width(&self) -> u8 {
        self.inner.depth
    }
}

impl Deref for Outer {
    type Target = Inner;
    fn deref(&self) -> &Inner {
        &self.inner
    }
}

fn main() {
    let outer = Outer {
        inner: Inner { depth: 2 },
    };
    println!("{}", outer.depht);
    println!("{}", outer.width);
    let shared = Rc::new(outer);
    println!("{}", shared.height);
    let pair = (1u8, 'x');
    println!("{}", pair.2);
    println!("{}", 7u16.low);
    println!("{}", pair.1.code);
    println!("{}", *pair.0);
    let _ = *shared.inner;
    println!("{}", *shared.depth);
}
