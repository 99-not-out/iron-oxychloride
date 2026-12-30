// `join` and `concat` of rows of rows, and of all that lends text: what comes
// back, and what may stand in between, is what the impl for the row says.

use std::rc::Rc;
use std::sync::Arc;

#[derive(Debug)]
struct Marl(u8);

impl Clone for Marl {
    fn clone(&self) -> Marl {
        println!("  cloned {}", self.0);
        Marl(self.0 + 100)
    }
}

fn layered<T: Clone>(rows: &[Vec<T>], between: &T) -> Vec<T> {
    rows.join(between)
}

fn main() {
    let rows = vec![vec![1, 2], vec![], vec![3]];
    println!("{:?}", rows.join(&0));
    println!("{:?}", rows.join(&[8, 9][..]));
    println!("{:?}", rows.concat().iter().sum::<i32>());
    println!("{:?}", rows[..0].join(&7));
    println!("{:?}", layered(&rows, &-1));
    let parts: [&[char]; 2] = [&['a'], &['b', 'c']];
    println!("{:?} {:?}", parts.concat(), parts.join(&'-'));
    println!("{:?}", [[1u8, 2], [3, 4]].join(&0));

    let beds = vec![vec![Marl(1)], vec![Marl(2), Marl(3)]];
    let all = beds.concat();
    println!("{:?}", all.iter().map(|m| m.0).collect::<Vec<_>>());
    println!("{:?}", beds.join(&Marl(9)));

    let shared: Vec<Rc<str>> = vec!["ebb".into(), "flow".into()];
    println!("{} {}", shared.join(" and "), shared.concat());
    let sent: Vec<Arc<str>> = vec!["neap".into(), "spring".into()];
    println!("{} {}", sent.join(" and "), sent.concat());
    let boxed: Vec<Box<str>> = vec!["slack".into()];
    println!("{} {}", boxed.join(" and "), boxed.concat());
    let owned = vec![String::from("x"), String::from("y")];
    let between = String::from("/");
    println!("{} {}", owned.join(&between), owned.join(between.as_str()));
}
