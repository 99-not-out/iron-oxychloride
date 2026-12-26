// A `const fn` may be called where a constant is wanted; anywhere else it
// is a function like any other.

const fn fathoms(feet: u32) -> u32 {
    feet / 6
}

const DEEP: u32 = fathoms(120);

struct Lead {
    marks: u32,
}

impl Lead {
    pub const fn new(marks: u32) -> Lead {
        Lead { marks }
    }

    const fn deepest(&self) -> u32 {
        self.marks * 2
    }

    pub const unsafe fn unchecked(marks: u32) -> Lead {
        Lead { marks }
    }
}

const LINE: Lead = Lead::new(7);

static SOUNDED: u32 = fathoms(36) + by_the_mark(&LINE);

pub(crate) const fn by_the_mark(lead: &Lead) -> u32 {
    lead.marks + 1
}

fn main() {
    println!("{} {}", DEEP, fathoms(13));
    println!("{} {}", LINE.deepest(), by_the_mark(&LINE));
    let spare = unsafe { Lead::unchecked(3) };
    println!("{}", spare.deepest());
    println!("{}", SOUNDED);
}
