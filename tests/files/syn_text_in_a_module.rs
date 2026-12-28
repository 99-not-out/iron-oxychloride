// The file of a module is read as the file of the program is: syn_ledger/mod.rs
// begins with a byte-order mark and a line for a script, and its lines end
// in CR LF.

mod syn_ledger;

fn main() {
    let page = syn_ledger::page();
    println!("{} {:?}", page.len(), page);
    println!("{}", syn_ledger::ruled());
}
