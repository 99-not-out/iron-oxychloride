// What a channel hands back when nobody can take what was sent: a value like
// any other, which is shown, compared and cloned, and whose methods are the
// ones that its traits give it.

use std::sync::mpsc::{self, SendError, TrySendError};

fn undelivered(crate_no: u32) -> SendError<u32> {
    let (dock, quay) = mpsc::channel::<u32>();
    drop(quay);
    dock.send(crate_no).unwrap_err()
}

fn label(lost: &SendError<u32>) -> String {
    format!("{} ({:?})", lost.to_string(), lost)
}

fn refused(cargo: &'static str, taken: bool) -> TrySendError<&'static str> {
    let (hatch, hold) = mpsc::sync_channel::<&str>(1);
    hatch.try_send("ballast").unwrap();
    if taken {
        drop(hold);
    }
    hatch.try_send(cargo).unwrap_err()
}

fn main() {
    let lost = undelivered(7);
    println!("{} / {:?} / {}", lost, lost, lost.to_string());
    println!("{}", label(&lost));
    let again = lost.clone();
    let other = undelivered(8);
    println!("{} {} {}", again == lost, other == lost, other != lost);
    println!("{}", again.clone().clone().to_string().len());

    let full = refused("coal", false);
    println!("{} / {:?} / {}", full, full, full.to_string());
    println!("{}", full.clone() == full);
    let gone = refused("tea", true);
    println!("{} / {:?} / {}", gone, gone, gone == full);
    println!("{}", gone.to_string().to_uppercase());

    let words: Vec<String> = [undelivered(1), undelivered(2)].iter().map(|e| e.to_string()).collect();
    println!("{:?}", words);
    let both = [refused("salt", false), refused("rope", true)];
    let shown: Vec<String> = both.iter().map(|e| format!("{e:?}")).collect();
    println!("{}", shown.join(" then "));
}
