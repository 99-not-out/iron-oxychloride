// Standard input, read in every way there is to read it.

use std::io::{self, BufRead, BufReader, Read, Write};

fn mean(line: &str) -> Option<f64> {
    let depths: Vec<f64> = line.split_whitespace().filter_map(|w| w.parse().ok()).collect();
    if depths.is_empty() {
        None
    } else {
        Some(depths.iter().sum::<f64>() / depths.len() as f64)
    }
}

fn main() -> io::Result<()> {
    let stdin = io::stdin();

    // one line, which comes with its newline
    let mut title = String::new();
    let n = stdin.read_line(&mut title)?;
    println!("{} {:?}", n, title);

    // a question and its answer
    print!("how many soundings? ");
    io::stdout().flush()?;
    let mut answer = String::new();
    io::stdin().read_line(&mut answer)?;
    let wanted: usize = answer.trim().parse().unwrap_or(0);
    println!("{}", wanted);

    // that many lines, through a lock
    {
        let mut locked = stdin.lock();
        let mut line = String::new();
        for i in 0..wanted {
            line.clear();
            locked.read_line(&mut line)?;
            match mean(&line) {
                Some(m) => println!("{}: mean {:.2}", i + 1, m),
                None => println!("{}: nothing in {:?}", i + 1, line.trim_end()),
            }
        }
    }

    // lines until a blank one
    let mut notes = Vec::new();
    for line in stdin.lock().lines() {
        let line = line?;
        if line.is_empty() {
            break;
        }
        notes.push(line);
    }
    println!("{:?}", notes);

    // two more, straight from the handle
    let pair: Vec<String> = io::stdin().lines().take(2).map(|l| l.unwrap().to_uppercase()).collect();
    println!("{:?}", pair);

    // a few bytes, exactly
    let mut mark = [0u8; 4];
    io::stdin().read_exact(&mut mark)?;
    println!("{:?} {:?}", mark, String::from_utf8_lossy(&mark));
    let mut one = [0u8; 1];
    let got = stdin.lock().read(&mut one)?;
    println!("{} {:?}", got, one[0] as char);
    let vowels = io::stdin().bytes().take(12).filter(|b| b"aeiou".contains(b.as_ref().unwrap())).count();
    println!("{} vowels", vowels);

    // up to a comma, then the rest of that line
    let mut field = Vec::new();
    stdin.lock().read_until(b',', &mut field)?;
    println!("{:?}", String::from_utf8_lossy(&field));
    let mut rest_of_line = String::new();
    stdin.read_line(&mut rest_of_line)?;
    println!("{:?}", rest_of_line);

    // a shared reference to Stdin reads as well
    let shared = io::stdin();
    let mut five = [0u8; 5];
    (&shared).read_exact(&mut five)?;
    println!("{:?}", String::from_utf8_lossy(&five));

    // everything that is left
    let mut reader = BufReader::new(io::stdin());
    let mut first = String::new();
    reader.read_line(&mut first)?;
    let mut rest = String::new();
    let size = reader.read_to_string(&mut rest)?;
    println!("{:?} then {} bytes in {} lines", first.trim_end(), size, rest.lines().count());
    println!("{:?}", rest.lines().last());

    // and then there is no more
    let mut after = String::from("unchanged");
    println!("{} {:?}", io::stdin().read_line(&mut after)?, after);
    println!("{:?}", io::stdin().lines().next().is_none());
    let mut none = Vec::new();
    println!("{}", io::stdin().read_to_end(&mut none)?);
    Ok(())
}
