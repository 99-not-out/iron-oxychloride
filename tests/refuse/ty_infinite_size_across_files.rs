// A ring of types may go through the file of a module: it is said where the
// first of them is written, and the program's own file is the first.

mod ty_workbench;

struct Frame {
    inner: ty_workbench::Panel,
}

fn main() {
    println!("{}", ty_workbench::count());
}
