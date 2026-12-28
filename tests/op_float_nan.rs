// Nought divided by nought is not a number, whether the noughts are written
// where they are divided or come from variables, fields, counts or
// closures; and a number is not taken from itself, or divided by itself,
// without asking what the number is. Dividing by nought gives an infinity
// with the sign that the two signs make.

struct Tally {
    hits: u32,
    tries: u32,
}

impl Tally {
    fn rate(&self) -> f64 {
        self.hits as f64 / self.tries as f64
    }

    fn judged(&self) -> &'static str {
        let rate = self.hits as f64 / self.tries as f64;
        if rate >= 0.5 {
            "good"
        } else if rate < 0.5 {
            "poor"
        } else {
            "untried"
        }
    }
}

// what is not a number is on neither side of anything
fn side(x: f64) -> &'static str {
    if x > 0.0 {
        "above"
    } else if x < 0.0 {
        "below"
    } else if x == 0.0 {
        "level"
    } else {
        "nowhere"
    }
}

fn against(a: f64, b: f64) -> &'static str {
    if a < b {
        "under"
    } else if a >= b {
        "not under"
    } else {
        "neither"
    }
}

fn within(x: f32, low: f32, high: f32) -> bool {
    if x < low {
        return false;
    }
    if x > high {
        return false;
    }
    x >= low && x <= high
}

fn account(x: f64) -> String {
    let kind = if x.is_nan() {
        "nan"
    } else if x.is_infinite() {
        "infinite"
    } else {
        "finite"
    };
    format!("{} ({}, equal to itself: {}, unlike itself: {})", x, kind, x == x, x != x)
}

fn over(top: f64, bottom: f64) -> f64 {
    top / bottom
}

fn share_of_itself(part: u8) -> f64 {
    let as_float = part as f64;
    as_float / as_float
}

fn main() {
    // variables that hold nought
    let still: f64 = 0.0;
    let lost = still / still;
    println!("0/0 by one name:  {}", account(lost));
    println!("{} {} {}", lost.is_nan(), lost == lost, lost != lost);
    println!("{} {} {} {}", lost < 1.0, lost > 1.0, lost <= lost, lost >= lost);

    let top = 0.0;
    let bottom = 0.0;
    let lost = top / bottom;
    println!("0/0 by two names: {}", account(lost));
    let lost = 0.0 / bottom;
    println!("0/0, one written: {}", account(lost));
    let copy = still;
    println!("0/0 by a copy:    {}", account(still / copy));

    // the same in an f32
    let small: f32 = 0.0;
    let lost = small / small;
    println!("f32: {} {} {}", lost, lost.is_nan(), lost == lost);

    // through a function, a closure, a field and a count
    println!("function: {}", account(over(still, still)));
    let divide = |a: f64, b: f64| a / b;
    println!("closure:  {}", account(divide(still, still)));
    let none = Tally { hits: 0, tries: 0 };
    let some = Tally { hits: 3, tries: 4 };
    println!("rates: {} {}", account(none.rate()), account(some.rate()));
    println!("judged: {} {} {}", none.judged(), some.judged(), Tally { hits: 1, tries: 9 }.judged());
    println!("share: {} {}", share_of_itself(0), share_of_itself(7));

    // divided by itself, where it is not nought
    let seven = 7.0;
    println!("7/7: {}", account(seven / seven));

    // compound assignment
    let mut running = 0.0;
    running /= still;
    println!("/=: {}", account(running));

    // infinities, from a name and from a division
    let far = f64::INFINITY;
    println!("inf - inf: {}", account(far - far));
    println!("inf / inf: {}", account(far / far));
    println!("inf * 0:   {}", account(far * still));
    println!("inf + inf: {}", account(far + far));
    let near = f64::NEG_INFINITY;
    println!("inf + -inf: {}", account(far + near));
    println!("-inf: {} {}", account(near), near < far);
    let one = 1.0;
    let made = one / still;
    println!("1/0: {}", account(made));
    println!("1/0 - 1/0: {}", account(made - made));

    // nought has a sign, and so has what is divided by it
    let below = -0.0;
    println!("{} {} {} {}", one / still, one / below, -one / still, -one / below);
    println!("{} {}", account(still / below), account(below / below));
    let tiny: f32 = -0.0;
    println!("{} {}", 2.5f32 / tiny, -2.5f32 / tiny);

    // asked where they are made, not in another function
    let gap = far - far;
    let ratio = far / far;
    let nil = far * still;
    println!("{} {} {}", gap.is_nan(), ratio.is_nan(), nil.is_nan());
    println!("{} {} {}", gap == gap, ratio >= 1.0, nil <= 0.0);
    let down = -far;
    println!("{} {} {}", down, down == near, (down + far).is_nan());

    // what is not a number stays so
    let nothing = f64::NAN;
    println!("nan - nan: {}", account(nothing - nothing));
    println!("nan / nan: {}", account(nothing / nothing));
    println!("nan / 0:   {}", account(nothing / still));
    println!("nan == nan: {} {}", nothing == nothing, nothing != nothing);
    let nothing = f32::NAN;
    println!("f32 nan: {} {} {}", nothing - nothing, nothing / nothing, nothing == nothing);

    // and is neither below a number nor at or above it
    let lost = still / still;
    println!("{} {} {} {}", side(lost), side(2.5), side(-2.5), side(still));
    println!("{} {} {}", against(lost, 1.0), against(1.0, lost), against(lost, lost));
    println!("{} {} {}", against(1.0, 2.0), against(2.0, 1.0), against(far, far));
    let small_lost = small / small;
    println!("{} {} {}", within(small_lost, 0.0, 1.0), within(0.5, 0.0, 1.0), within(1.5, 0.0, 1.0));
    let kept = |x: f64| if x < 0.0 { 0.0 } else if x > 1.0 { 1.0 } else { x };
    let held = kept(lost);
    println!("{} {} {} {}", held, held >= 0.0, held <= 1.0, held.is_nan());
    println!("{} {} {}", kept(-3.0), kept(0.25), kept(far));
    let mut least = 9.0;
    for reading in [4.0, lost, 2.0, far] {
        if !(reading >= least) {
            least = reading;
        }
    }
    println!("least: {}", least);

    // written out, as before
    println!("{} {} {}", account(0.0 / 0.0), account(1.0 / 0.0), account(-1.0 / 0.0));
    println!("{}", account(f64::INFINITY - f64::INFINITY));
    println!("{}", account(f64::MAX * 2.0));

    // the mean of nothing
    let empty: Vec<f64> = Vec::new();
    let mean = empty.iter().sum::<f64>() / empty.len() as f64;
    println!("mean of none: {}", account(mean));
    let readings = [2.0, 4.5, 5.5];
    let mean = readings.iter().sum::<f64>() / readings.len() as f64;
    println!("mean of three: {}", account(mean));
}
