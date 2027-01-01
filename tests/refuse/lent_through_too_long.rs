// What is lent through a `&mut` to a `&mut` is lent for no longer than the
// outer one is, and the inner one cannot be used meanwhile.

fn load(hold: &mut Vec<u32>) -> &mut u32 {
    hold.push(0);
    &mut hold[0]
}

fn inner<'a>(outer: &'a mut &mut String) -> &'a mut String {
    outer
}

fn at_once() {
    let mut hold = vec![1];
    let mut lent = &mut hold;
    let first = load(&mut lent);
    lent.push(2);
    *first = 3;
}

fn outlives() {
    let mut text = String::from("a");
    let kept;
    {
        let mut lent = &mut text;
        kept = inner(&mut lent);
    }
    kept.push('b');
}

fn outlives_plainly() {
    let mut text = String::from("a");
    let kept: &mut String;
    {
        let mut lent = &mut text;
        kept = &mut lent;
    }
    kept.push('b');
}

fn owner() {
    let mut text = String::from("a");
    let mut lent = &mut text;
    let whole: &mut String = &mut lent;
    text.push('x');
    whole.push('b');
}

fn main() {
    at_once();
    outlives();
    outlives_plainly();
    owner();
}
