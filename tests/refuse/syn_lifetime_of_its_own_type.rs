// Two types of one name, in two modules: one holds what it was lent, and
// the other holds nothing. What a function says that it hands back is the
// type that its own module means by the name, whatever else is called so.

mod reader {
    pub struct Cursor<'t> {
        pub text: &'t str,
    }

    pub fn open(text: &str) -> Cursor {
        Cursor { text }
    }
}

mod screen {
    pub struct Cursor {
        pub column: u8,
    }

    pub fn home() -> Cursor {
        Cursor { column: 1 }
    }
}

// by a `use`, and under another name
mod desk {
    use crate::reader::Cursor as Mark;

    pub fn place(text: &str) -> Mark {
        Mark { text }
    }
}

fn main() {
    let cursor;
    {
        let line = String::from("mark twain");
        cursor = reader::open(&line);
    }
    println!("{} {}", cursor.text, screen::home().column);

    let mark;
    {
        let page = String::from("by the mark");
        mark = desk::place(&page);
    }
    println!("{}", mark.text);
}
