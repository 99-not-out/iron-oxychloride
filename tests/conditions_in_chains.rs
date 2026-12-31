// edition:2024
// `if` and `while` whose condition is several, with a `let` among them.
use std::cell::RefCell;
use std::collections::HashMap;

#[derive(Debug, Clone)]
enum Cargo {
    Coal(u32),
    Mail { bags: u32, port: String },
    Nothing,
}

struct Noisy(&'static str);

impl Noisy {
    fn sound(&self) -> Option<usize> {
        println!("ask {}", self.0);
        Some(self.0.len())
    }
}

impl Drop for Noisy {
    fn drop(&mut self) {
        println!("drop {}", self.0);
    }
}

fn duty(cargo: &Cargo, rates: &HashMap<String, u32>) -> Option<u32> {
    if let Cargo::Mail { bags, port } = cargo
        && let Some(rate) = rates.get(port)
        && *bags > 0
    {
        Some(bags * rate)
    } else if let Cargo::Coal(tons) = cargo
        && *tons >= 10
    {
        Some(tons / 10)
    } else {
        None
    }
}

fn plain_first(depth: i32, name: Option<&str>) -> String {
    if depth > 3
        && depth < 90
        && let Some(name) = name
        && !name.is_empty()
        && name != "?"
    {
        format!("{name} at {depth}")
    } else {
        String::from("aground")
    }
}

fn without_else(names: &[&str]) -> usize {
    let mut found = 0;
    for name in names {
        if let Some(first) = name.chars().next()
            && first.is_uppercase()
            && let Some(last) = name.chars().last()
            && last != first
        {
            found += 1;
            if name.len() > 6 {
                break;
            }
            continue;
        }
        println!("passed over {name}");
    }
    found
}

fn lowered(mut line: Vec<Option<u32>>) -> (u32, usize) {
    let mut sum = 0;
    while let Some(next) = line.pop()
        && let Some(depth) = next
        && sum < 40
    {
        if depth == 0 {
            continue;
        }
        sum += depth;
    }
    (sum, line.len())
}

fn out_of_both(rows: &[Vec<Option<u8>>]) -> Option<u8> {
    'rows: for row in rows {
        let mut at = 0;
        while at < row.len()
            && let Some(cell) = row[at]
        {
            at += 1;
            if cell == 9 {
                continue 'rows;
            }
            if cell > 5 {
                break 'rows;
            }
        }
        if let Some(Some(last)) = row.last()
            && at == row.len()
        {
            return Some(*last);
        }
    }
    None
}

fn within(a: Option<Option<i32>>, b: Option<i32>) -> i32 {
    let inner = if let Some(a) = a
        && let Some(b) = b
    {
        if let Some(a) = a
            && a > b
        {
            a - b
        } else {
            b
        }
    } else {
        -1
    };
    inner * 2
}

fn taken(cargo: Option<Cargo>, spare: Cargo) -> Cargo {
    if let Some(cargo) = cargo
        && !matches!(cargo, Cargo::Nothing)
    {
        cargo
    } else {
        spare
    }
}

fn lent(book: &RefCell<Vec<u32>>) -> u32 {
    // what the condition borrowed is given back before the `else`
    if let Some(last) = book.borrow().last().copied()
        && last > 100
    {
        last
    } else {
        book.borrow_mut().push(101);
        book.borrow().len() as u32
    }
}

fn main() {
    let rates = HashMap::from([("Leith".to_string(), 3)]);
    let mail = |bags, port: &str| Cargo::Mail {
        bags,
        port: port.to_string(),
    };
    for cargo in [
        mail(4, "Leith"),
        mail(4, "Hull"),
        mail(0, "Leith"),
        Cargo::Coal(25),
        Cargo::Coal(9),
        Cargo::Nothing,
    ] {
        println!("{:?} {:?}", cargo, duty(&cargo, &rates));
    }
    println!(
        "{} {} {}",
        plain_first(12, Some("Rockall")),
        plain_first(2, Some("Rockall")),
        plain_first(12, Some("?"))
    );
    println!(
        "{}",
        without_else(&["Dogger", "fisher", "", "Viking", "Hebrides", "Lundy"])
    );
    println!(
        "{:?} {:?}",
        lowered(vec![Some(7), None, Some(20), Some(0), Some(5)]),
        lowered(vec![Some(1), Some(30), Some(30)])
    );
    println!(
        "{:?}",
        out_of_both(&[
            vec![Some(1), Some(9)],
            vec![Some(1), None],
            vec![Some(2), Some(3)]
        ])
    );
    println!(
        "{:?}",
        out_of_both(&[vec![Some(1), Some(7)], vec![Some(2), Some(3)]])
    );
    println!(
        "{} {} {}",
        within(Some(Some(9)), Some(4)),
        within(Some(None), Some(4)),
        within(None, Some(4))
    );
    println!(
        "{:?} {:?}",
        taken(Some(Cargo::Coal(1)), Cargo::Nothing),
        taken(Some(Cargo::Nothing), Cargo::Coal(2))
    );
    let book = RefCell::new(vec![7]);
    println!("{} {} {:?}", lent(&book), lent(&book), book);
    if let Some(n) = Noisy("bell").sound()
        && let Some(m) = Noisy("horn").sound()
        && n > m
    {
        println!("longer {n} {m}");
    } else {
        println!("not longer");
    }
    if let Some(n) = Noisy("whistle").sound()
        && let Some(m) = Noisy("gun").sound()
        && n > m
    {
        println!("longer {n} {m}");
    }
}
