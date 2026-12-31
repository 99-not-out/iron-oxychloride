// A variable that `env!` needs, and that is not there when this is compiled.
fn main() {
    println!("{}", env!("CLRUST_NO_SUCH_BERTH"));
    println!("{}", env!("CLRUST_NO_SUCH_BERTH", "say which berth"));
}
