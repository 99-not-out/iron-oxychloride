// Where a pattern looks through a reference, a name in it is a reference to the
// part that it stands for: but not one with a `mut`, which is a copy of the
// part, to be changed. (The edition of 2024 refuses that one.)

#[derive(Clone, Copy, Debug, PartialEq)]
struct Lamp(u8);

#[derive(Debug)]
struct Berth {
    lamp: Option<Lamp>,
    depth: i32,
    name: String,
}

#[derive(Debug)]
enum Place {
    At(Berth),
    Towed(u32, &'static str),
    Nowhere,
}

fn lit(place: &Place) -> Option<Lamp> {
    match place {
        Place::At(Berth {
            mut lamp,
            depth,
            name,
            ..
        }) => {
            if *depth > 3 && name.len() > 2 {
                lamp = Some(Lamp(9));
            }
            lamp
        }
        Place::Towed(mut ropes, by) => {
            ropes += by.len() as u32;
            Some(Lamp(ropes as u8))
        }
        Place::Nowhere => None,
    }
}

fn deeper(berths: &mut [Berth]) -> i32 {
    let mut all = 0;
    for Berth {
        mut depth, name, ..
    } in berths.iter_mut()
    {
        depth *= 2;
        name.push('!');
        all += depth;
    }
    all
}

fn main() {
    let berth = |depth| Berth {
        lamp: Some(Lamp(1)),
        depth,
        name: "quay".to_string(),
    };
    let places = [
        Place::At(berth(2)),
        Place::At(berth(5)),
        Place::Towed(2, "tug"),
        Place::Nowhere,
    ];
    println!("{:?}", places.iter().map(lit).collect::<Vec<_>>());
    println!("{:?}", places[1]);

    let mut berths = vec![berth(1), berth(4)];
    println!("{} {:?}", deeper(&mut berths), berths);

    let pair = (3, [1, 2]);
    let (mut a, mut row) = &pair;
    a += 1;
    row[0] = 7;
    println!("{a} {row:?} {pair:?}");
    let sums: Vec<i32> = [(1, 2), (3, 4)]
        .iter()
        .map(|(mut x, y)| {
            x += y;
            x
        })
        .collect();
    println!("{sums:?}");
    if let Some(mut lamp) = &berths[0].lamp {
        lamp.0 += 1;
        println!("{lamp:?} {:?}", berths[0].lamp);
    }
    // (beside what is not lent, `mut` is what it always was)
    let Berth { mut name, .. } = berths.remove(0);
    name.push('?');
    println!("{name}");
}
