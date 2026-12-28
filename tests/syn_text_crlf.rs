const FIRST: (u32, u32) = (line!(), column!());

// This file is as an editor on Windows saves one: it begins with a
// byte-order mark, and every line of it ends in CR LF. It reads as the same
// file does with plain line ends, and the mark is in no column of line 1.

fn main() {
    println!("{:?}", FIRST);

    // a string that goes over lines has a plain line end in it for each
    let verse = "tide
out";
    println!("{} {:?}", verse.len(), verse);

    // a backslash at the end of a line joins it to the next
    let joined = "low \
                  water";
    println!("{} {:?}", joined.len(), joined);

    // and so in a raw string, and in the bytes of one
    let raw = r#"ebb
flow"#;
    let bytes = b"neap
spring";
    println!("{} {:?} {} {:?}", raw.len(), raw, bytes.len(), &bytes[3..6]);

    /* a comment
       over lines */
    let lines: Vec<&str> = "one
two
three"
        .lines()
        .collect();
    println!("{:?}", lines);

    // a format string, too
    println!(
        "{}
{}",
        lines[0], lines[2]
    );

    // every line has the number that it has in the file
    println!("line {} column {}", line!(), column!());
    assert_eq!(verse.chars().filter(|c| c.is_control()).count(), 1);
}
