// What `rest @ ..` binds is lent as the slice is that the pattern takes
// apart: out of a `&mut [T]` it is a `&mut [T]`, and what is written through
// it is written to the slice; out of a `&[T]` it is a `&[T]`.

fn top_up(tanks: &mut [u32]) {
    if let [first, rest @ ..] = tanks {
        *first += 1;
        for tank in rest.iter_mut() {
            *tank += 10;
        }
    }
}

// each call is lent what the one before it left over
fn drain_from(tanks: &mut [u32]) -> u32 {
    match tanks {
        [] => 0,
        [first, rest @ ..] => {
            let had = *first;
            *first = 0;
            had + drain_from(rest)
        }
    }
}

fn mark_ends(ropes: &mut [String]) {
    if let [first, middle @ .., last] = ropes {
        first.push('<');
        last.push('>');
        middle.reverse();
        if let Some(rope) = middle.first_mut() {
            rope.push('*');
        }
    }
}

fn set_second(levels: &mut [i32]) {
    if let [_, rest @ ..] = levels {
        if !rest.is_empty() {
            rest[0] = -1;
        }
    }
}

fn sort_all_but_the_first(levels: &mut Vec<i32>) {
    match &mut levels[..] {
        [_, tail @ ..] => tail.sort(),
        [] => {}
    }
}

fn swap_the_front(levels: &mut [i32]) {
    if let [front @ .., _] = levels {
        if front.len() > 1 {
            front.swap(0, 1);
        }
    }
}

fn fill_after_the_first(row: &mut [u8; 4]) {
    let [first, rest @ ..] = row;
    for cell in rest.iter_mut() {
        *cell = *first;
    }
    rest[2] += 1;
}

fn in_a_loop(rows: &mut [Vec<u8>]) {
    for row in rows.iter_mut() {
        if let [.., before, _] = &mut row[..] {
            *before = 0;
        }
        if let [_, rest @ ..] = &mut row[..] {
            rest.fill(7);
        }
    }
}

fn halves(levels: &mut [i32]) -> i32 {
    match levels {
        [low, rest @ .., high] if rest.len() >= 2 => {
            rest[0] += *low;
            rest[1] += *high;
            rest.iter().sum()
        }
        [.., last] => {
            *last = 0;
            -1
        }
        [] => -2,
    }
}

// lent to be read: the rest can be read, and is the slice's own
fn total(levels: &[i32]) -> i32 {
    match levels {
        [first, rest @ ..] => first + total(rest),
        [] => 0,
    }
}

fn main() {
    let mut tanks = vec![1, 2, 3];
    top_up(&mut tanks);
    println!("{:?}", tanks);
    println!("{} {:?}", drain_from(&mut tanks), tanks);

    let mut ropes = vec![
        String::from("bow"),
        String::from("spring"),
        String::from("breast"),
        String::from("stern"),
    ];
    mark_ends(&mut ropes);
    println!("{:?}", ropes);
    let mut one = vec![String::from("painter")];
    mark_ends(&mut one);
    println!("{:?}", one);

    let mut levels = [4, 9, 2, 7];
    set_second(&mut levels);
    println!("{:?}", levels);
    let mut short = [4];
    set_second(&mut short);
    println!("{:?}", short);

    let mut depths = vec![9, 5, 8, 1];
    sort_all_but_the_first(&mut depths);
    println!("{:?}", depths);
    swap_the_front(&mut depths);
    println!("{:?}", depths);

    let mut row = [3, 0, 0, 0];
    fill_after_the_first(&mut row);
    println!("{:?}", row);

    let mut rows = vec![vec![1, 2, 3], vec![4], vec![]];
    in_a_loop(&mut rows);
    println!("{:?}", rows);

    let mut wide = [1, 10, 20, 30, 2];
    println!("{} {:?}", halves(&mut wide), wide);
    let mut narrow = [5, 6];
    println!("{} {:?}", halves(&mut narrow), narrow);
    println!("{}", halves(&mut []));

    println!("{} {}", total(&wide), total(&[]));
}
