// A macro's name, and then something that its rules cannot begin with: the
// rest of the file is not read.

macro_rules! capstan<T> {
    ($bars:expr) => {
        $bars
    };
}

fn main() {
    println!("{}", capstan!(6) + no_such_pawl);
}
