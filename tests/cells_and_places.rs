// What a cell, a place in memory and a row made by a function can do besides
// being read and written.
use std::cell::{Cell, Ref, RefCell, RefMut};
use std::collections::VecDeque;
use std::convert::identity;
use std::mem;
use std::time::Duration;

struct Bell(&'static str);
impl Drop for Bell {
    fn drop(&mut self) {
        println!("ding {}", self.0);
    }
}

#[derive(Debug)]
#[allow(dead_code)]
enum Weather {
    Dry,
    Rain(u8),
    Wind { from: char },
}

struct Shed {
    tools: RefCell<Vec<String>>,
    visits: Cell<u32>,
}

impl Shed {
    fn first(&self) -> Option<Ref<'_, str>> {
        self.visits.update(|n| n + 1);
        Ref::filter_map(self.tools.borrow(), |tools| {
            tools.first().map(|t| t.as_str())
        })
        .ok()
    }

    fn last_mut(&self) -> RefMut<'_, String> {
        RefMut::map(self.tools.borrow_mut(), |tools| tools.last_mut().unwrap())
    }

    fn count(&self) -> Ref<'_, Vec<String>> {
        self.tools.borrow()
    }
}

fn cells() {
    let shed = Shed {
        tools: RefCell::new(vec![]),
        visits: Cell::new(0),
    };
    println!("{:?}", shed.first().is_none());
    shed.tools
        .borrow_mut()
        .extend(["rake".to_string(), "spade".to_string()]);
    println!("{}", &*shed.first().unwrap());
    shed.last_mut().push_str("s!");
    {
        let one = shed.count();
        let other = Ref::clone(&one);
        drop(one);
        println!("{} {}", other.len(), shed.tools.try_borrow_mut().is_err());
    }
    println!("{:?} after {}", shed.tools.borrow(), shed.visits.get());

    let pair = RefCell::new((3, 'c'));
    {
        let (number, letter) = Ref::map_split(pair.borrow(), |p| (&p.0, &p.1));
        println!("{number} {letter} {}", pair.try_borrow_mut().is_err());
        drop(number);
        println!("{}", pair.try_borrow_mut().is_err());
    }
    println!("{}", pair.try_borrow_mut().is_ok());
    let before = pair.replace_with(|p| (p.0 * 2, 'd'));
    println!("{before:?} {:?}", pair.borrow());
}

fn places() {
    mem::forget(Bell("never"));
    let bell = Bell("once");
    println!("{} {}", mem::needs_drop::<Bell>(), mem::needs_drop::<u8>());
    drop(identity(bell));

    let kinds = [
        Weather::Rain(1),
        Weather::Rain(9),
        Weather::Dry,
        Weather::Wind { from: 'n' },
    ];
    let same = |a: &Weather, b: &Weather| mem::discriminant(a) == mem::discriminant(b);
    println!(
        "{} {} {}",
        same(&kinds[0], &kinds[1]),
        same(&kinds[1], &kinds[2]),
        same(&kinds[3], &kinds[3])
    );
    println!(
        "{}",
        mem::discriminant(&Some(1)) != mem::discriminant(&None)
    );

    let squares: [usize; 5] = std::array::from_fn(|i| i * i);
    let mut next = 'a'..;
    let letters: [char; 3] = std::array::from_fn(|_| next.next().unwrap());
    println!("{squares:?} {letters:?}");
    let found: Vec<i32> = [Some(1), None, Some(3)]
        .into_iter()
        .filter_map(identity)
        .collect();
    println!("{found:?}");
}

fn queues() {
    let mut line: VecDeque<u32> = (1..=6).collect();
    line.rotate_left(2);
    line.make_contiguous().sort();
    println!(
        "{:?} {:?}",
        line.binary_search_by(|n| n.cmp(&4)),
        line.binary_search_by_key(&14, |n| n * 2)
    );
    println!("{}", line.partition_point(|&n| n < 3));
    println!(
        "{:?} {:?}",
        line.pop_front_if(|n| *n == 1),
        line.pop_front_if(|n| *n == 1)
    );
    println!(
        "{:?} {:?}",
        line.pop_back_if(|n| *n > 5),
        line.pop_back_if(|n| *n > 5)
    );
    line.retain_mut(|n| {
        *n += 10;
        *n % 2 == 1
    });
    let mut more = 100;
    line.resize_with(4, || {
        more += 1;
        more
    });
    println!("{line:?}");
}

fn times() {
    println!("{:?} {:?}", Duration::from_mins(2), Duration::from_hours(1));
    let half = Duration::from_millis(1500);
    println!("{:?} {:?}", half.mul_f32(2.0), half.saturating_mul(3));
    println!(
        "{} {:?}",
        half.div_duration_f64(Duration::from_secs(3)),
        half.div_f32(3.0)
    );
    println!("{:?}", Duration::try_from_secs_f64(0.25));
    println!("{}", Duration::try_from_secs_f64(-1.0).unwrap_err());
    println!("{:?}", Duration::MAX.saturating_mul(2) == Duration::MAX);
}

fn parts_without_a_size() {
    let log = RefCell::new((String::from("first watch"), vec![9, 12, 7]));
    {
        let depths: Ref<[u32]> = Ref::map(log.borrow(), |log| &log.1[1..]);
        let watch: Ref<str> = Ref::map(log.borrow(), |log| &log.0[..5]);
        println!("{depths:?} {} {watch} {watch:?} {}", depths.len(), log.try_borrow_mut().is_err());
    }
    let mut deep: RefMut<[u32]> = RefMut::map(log.borrow_mut(), |log| &mut log.1[..2]);
    deep[0] += 30;
    println!("{deep:?} {log:?}");
    drop(deep);
    println!("{log:?}");
}

fn main() {
    parts_without_a_size();
    cells();
    places();
    queues();
    times();
}
