// A number that is turned `into()` a type is of the one type that type is made From.

#[derive(Debug, Clone, Copy, PartialEq)]
struct Knot(u32);

impl From<u32> for Knot {
    fn from(n: u32) -> Self { Knot(n * 2) }
}

#[derive(Debug)]
struct Fathom(f32);

impl From<f32> for Fathom {
    fn from(n: f32) -> Self { Fathom(n / 2.0) }
}

// a line that was let out, and how much of it came back wet
#[derive(Debug)]
struct Lead {
    line: Knot,
    feet: i64,
    wet: bool,
}

impl From<(u32, i64)> for Lead {
    fn from((knots, feet): (u32, i64)) -> Self { Lead { line: Knot(knots), feet, wet: feet > 0 } }
}

fn speeds(knots: Vec<Knot>) -> u32 { knots.iter().map(|k| k.0).sum() }

fn main() {
    let one: Knot = 7.into();
    let deep: Fathom = 9.0.into();
    println!("{:?} {:?}", one, deep);
    // what a row of numbers is, is settled by what they are turned into later
    let logged = vec![6, 2];
    let by_hand = [3, 1, 4];
    let knots: Vec<Knot> = logged.into_iter().map(|n| n.into()).collect();
    let more: Vec<Knot> = by_hand.iter().map(|&n| n.into()).collect();
    println!("{:?} {:?} {}", knots, more, speeds(vec![4, 5].into_iter().map(|n| n.into()).collect()));
    let casts = vec![(1, 2), (3, -4)];
    let leads: Vec<Lead> = casts.into_iter().map(|cast| cast.into()).collect();
    println!("{:?}", leads);
    let n = 250;
    let k = Knot::from(n);
    println!("{:?} {}", k, n);

    // by the function's name, and by the trait's
    let named: Vec<Knot> = vec![8, 9].into_iter().map(Knot::from).collect();
    let by_trait: Vec<Knot> = vec![10, 11].into_iter().map(From::from).collect();
    let halved: Vec<Fathom> = vec![1.0, 3.0].into_iter().map(Fathom::from).collect();
    println!("{:?} {:?} {:?}", named, by_trait, halved);

    // the number is of that type from then on
    let depth = 2_000_000_000;
    let sounded: Knot = depth.into();
    println!("{:?} {}", sounded.0, depth + depth);
    let mut total = 0;
    for step in [1, 2, 3] {
        let knot: Knot = step.into();
        total += knot.0 + step;
    }
    println!("{}", total);
    let shallow = Some(6).map(|n| -> Knot { n.into() });
    let wide: Vec<Lead> = vec![(5, 6)].into_iter().map(|cast| -> Lead { cast.into() }).collect();
    println!("{:?} {:?}", shallow, wide);
}
