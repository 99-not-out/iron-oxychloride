// What `rest @ ..` binds of an array that is lent is an array as well, of so
// many fewer: a part of the one that is matched.

fn sum<const N: usize>(row: &[i32; N]) -> String {
    format!("{} of {N}", row.iter().sum::<i32>())
}

fn clear(row: &mut [i32; 2]) {
    *row = [0; 2];
}

fn checksum(packet: &mut [u8; 6]) {
    let [body @ .., check] = packet;
    *check = body.iter().fold(0, |sum, b| sum ^ b);
    let [_, middle @ .., _] = body;
    middle.swap(0, 2);
}

struct Header {
    fields: [u8; 4],
}

fn main() {
    let mut row = [1, 2, 3, 4];
    let [_, rest @ .., last] = &mut row;
    rest[0] = 9;
    *last = 8;
    rest.reverse();
    println!("{}", sum(rest));
    *rest = [rest[0], 7];
    println!("{row:?}");

    if let [first, tail @ ..] = &row {
        let tail: &[i32; 3] = tail;
        println!(
            "{first} {tail:?} {} {}",
            sum(tail),
            std::ptr::eq(&tail[0], &row[1])
        );
        println!(
            "{}",
            tail.iter()
                .map(|n| n.to_string())
                .collect::<Vec<_>>()
                .join("-")
        );
    }
    let [head @ .., _, _] = &mut row;
    clear(head);
    println!("{row:?}");

    // by value it is a row of its own, and lent by `ref` it is none
    let [_, mut copy @ ..] = row;
    copy[0] = 50;
    println!("{copy:?} {row:?}");
    let [_, ref mut rest @ ..] = row;
    rest[2] = 60;
    println!("{}", sum(rest));
    println!("{row:?}");

    let mut packet = [1, 2, 3, 4, 5, 0];
    checksum(&mut packet);
    println!("{packet:?}");

    let mut header = Header {
        fields: [7, 6, 5, 4],
    };
    match &mut header {
        Header { fields: [0, ..] } => println!("none"),
        Header {
            fields: [kind, rest @ ..],
        } => {
            rest.sort();
            rest[0] = *kind;
        }
    }
    println!("{:?}", header.fields);

    // where a slice is asked for it is one
    fn longest<'a>(a: &'a [i32], b: &'a [i32]) -> &'a [i32] {
        if a.len() > b.len() {
            a
        } else {
            b
        }
    }
    let [_, rest @ ..] = &row;
    println!("{:?} {}", longest(rest, &[1]), rest == &[0, 7, 60]);
    let words = ["a", "b", "c"].map(String::from);
    let [.., two @ _, _] = &words;
    let [_, others @ ..] = &words;
    println!("{two} {others:?} {}", others.concat());
    let [none @ .., _, _, _] = &words;
    println!("{none:?} {}", none.len());
}
