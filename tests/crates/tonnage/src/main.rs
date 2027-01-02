extern crate plank as wood;

use hull::cordage::{self, splice, Coil};
use hull::log::Journal;
use hull::{build, count, Hold, Wood};
use plank::knot;
use plank::*;
use std::sync::atomic::Ordering;

mod cargo;

use cargo::{Crate, Mast};

fn main() {
    let planks = build(&[
        (Wood::Oak, 4),
        (Wood::Pine, 10),
        (Timber::Other(7), 6),
        (Wood::Oak, 2),
    ])
    .unwrap();
    println!("{:?}", planks[0]);
    println!(
        "{} sawn, {}",
        SAWN.load(Ordering::SeqCst),
        hull::said(&planks)
    );
    println!("{:?}", heaviest(&planks).map(|p| (p.of, p.length())));

    let mut wood: Vec<_> = count(&planks).into_iter().collect();
    wood.sort();
    println!("{:?}", wood);

    match build(&[(Wood::Pine, 13)]) {
        Ok(planks) => println!("{} planks", planks.len()),
        Err(e) => println!("no: {e} {e:?}"),
    }

    let mut hold: Hold<Crate, 2> = Hold::new("the main hold");
    hold.stow(Crate::of("tea", 30))
        .stow(Crate::of("tin", 80))
        .stow(Crate::of("tar", 20));
    println!(
        "{:?} on {}",
        hold.each_deck().collect::<Vec<_>>(),
        Hold::<Crate, 2>::DECKS
    );
    println!("{}", plank::weigh!(Crate::of("rope", 5)));
    println!("{} {}", weigh!(7u32), 7u32.label());
    println!("{} {}", wood::tagged!(mast), knot!(3));
    drop(hold);

    let journal = Journal::default();
    let same = journal.clone();
    journal.write("cast off");
    same.write(format!(
        "{:?} {:?}",
        Mast { feet: 60 },
        hull::Mast { height: 18.5 }
    ));
    journal.read(|lines| {
        println!(
            "{} lines, the last: {}",
            lines.len(),
            lines[lines.len() - 1]
        )
    });

    let error: Box<dyn std::error::Error> = Box::new(Plank::sawn(Timber::Oak, 99).unwrap_err());
    println!("{error}");
    let things: Vec<Box<dyn plank::Labelled>> = vec![
        Box::new(3u32),
        Box::new(planks),
        Box::new(Crate::of("salt", 9)),
    ];
    for thing in &things {
        print!("{}; ", thing.said());
    }
    println!();

    let long = splice::joined(&Coil { feet: 40 }, &hull::coil_of(30));
    println!("{long:?} {}", long == cordage::coil!(68));
    println!("{}", hull::rope::splice::LOST + hull::cordage::splice::LOST);
}
