#! // an attribute, though its line starts as that of a script does:
// what comes after the `#!`, and after white space and comments, is a `[`
[allow(unused_variables)]

fn main() {
    let spare = 1;
    println!("no script, at line {}", line!());
}
