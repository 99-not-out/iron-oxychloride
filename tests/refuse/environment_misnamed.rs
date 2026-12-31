// `env!` is given the name of a variable, as a string.
fn main() {
    let name = "HOME";
    println!("{}", env!(name));
    println!("{:?}", option_env!());
}
