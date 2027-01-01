// A loop is not left from within an `async` block that is made in it; nor does
// anything poll what `main` would return.

async fn round() {
    break;
}

async fn main() {
    loop {
        let turn = async {
            continue;
        };
        turn.await;
    }
}
