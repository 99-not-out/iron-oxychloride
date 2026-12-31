// The arguments of a call are worked out one after the other, and a closure
// takes what it owns when its turn comes: what an earlier argument, or the
// receiver, reads of the same value it reads before that.
#[derive(Debug)]
struct Parcel {
    weight: u32,
}

impl Parcel {
    fn copy(&self) -> Parcel {
        println!("  copy of {}", self.weight);
        Parcel {
            weight: self.weight + 1,
        }
    }

    fn sent(&self) -> Option<u32> {
        println!("  asked {}", self.weight);
        (self.weight > 1).then_some(self.weight)
    }

    fn fill(&mut self) -> u32 {
        self.weight += 10;
        self.weight
    }
}

impl Drop for Parcel {
    fn drop(&mut self) {
        println!("  drop of {}", self.weight);
    }
}

fn heavier(other: Option<u32>) -> Parcel {
    let parcel = Parcel { weight: 1 };
    other.map_or(parcel.copy(), |more| {
        println!("  with {more} more");
        parcel
    })
}

fn checked(other: Result<u32, String>) -> Parcel {
    let parcel = Parcel { weight: 5 };
    other.map_or(parcel.copy(), move |_| parcel)
}

fn main() {
    println!("{}", heavier(None).weight);
    println!("{}", heavier(Some(3)).weight);
    println!("{}", checked(Err("lost".to_string())).weight);
    println!("{}", checked(Ok(1)).weight);

    for weight in [1, 2] {
        let parcel = Parcel { weight };
        let total = parcel.sent().map(|cost| {
            let mine = parcel;
            cost + mine.weight
        });
        println!("{total:?}");
    }

    // by way of a reference that is not used again
    let mut parcel = Parcel { weight: 3 };
    let lent = &mut parcel;
    println!(
        "{}",
        None.map_or(lent.fill(), move |more: u32| more + parcel.weight)
    );

    let parcels = vec![Parcel { weight: 7 }, Parcel { weight: 8 }];
    let last = parcels
        .len()
        .checked_sub(1)
        .map(move |at| parcels[at].weight);
    println!("{last:?}");
}
