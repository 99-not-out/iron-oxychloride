// Everything that a method of `str` can be given to look for, and everything
// that `join` can put together: the checks that refuse what is none of these
// have to let all of these through.

use std::collections::BTreeSet;
use std::rc::Rc;

struct Sieve {
    hole: char,
    stops: [char; 2],
}

fn is_spice(c: char) -> bool {
    matches!(c, 'p' | 's' | 'c')
}

fn pieces<F: Fn(char) -> bool>(recipe: &str, cut: F) -> usize {
    recipe.split(cut).count()
}

fn first_where(recipe: &str, test: impl FnMut(char) -> bool) -> Option<usize> {
    recipe.find(test)
}

fn by_pointer(recipe: &str, test: fn(char) -> bool) -> usize {
    recipe.matches(test).count()
}

fn by_lent_test(recipe: &str, test: &dyn Fn(char) -> bool) -> bool {
    recipe.contains(test)
}

fn by_lent_generic<F: Fn(char) -> bool>(recipe: &str, test: &F) -> Option<usize> {
    recipe.rfind(test)
}

fn by_changing_test(recipe: &str, test: &mut dyn FnMut(char) -> bool) -> Option<usize> {
    recipe.find(test)
}

fn main() {
    let recipe = "salt, pepper; cumin and  thyme";

    // a char, and text
    println!("{:?}", recipe.find('p'));
    let comma = ',';
    println!("{:?}", recipe.split(comma).collect::<Vec<_>>());
    println!("{:?}", recipe.split(", ").collect::<Vec<_>>());
    let owned = String::from("cumin");
    println!("{} {}", recipe.contains(&owned), recipe.contains(owned.as_str()));
    let lent = "thyme";
    println!("{} {:?}", recipe.ends_with(&lent), recipe.strip_suffix(&lent));
    println!("{:?}", recipe.replace(&owned, "caraway"));
    println!("{:?}", recipe.replace(&owned[..3], &lent[..2]));
    let sieve = Sieve { hole: ';', stops: [' ', ','] };
    println!("{:?}", recipe.split_once(sieve.hole));
    println!("{:?}", recipe.rsplit_once(owned.as_str()));

    // several chars
    println!("{:?}", recipe.split([',', ';']).map(|part| part.trim()).collect::<Vec<_>>());
    println!("{:?}", recipe.find(&[';', 'd']));
    println!("{:?}", recipe.matches(sieve.stops).count());
    println!("{:?}", recipe.rfind(&sieve.stops));
    let vowels: Vec<char> = "aeiou".chars().collect();
    println!("{:?} {:?}", recipe.find(vowels.as_slice()), recipe.rfind(&vowels[..2]));
    println!("{:?}", recipe.trim_end_matches(&vowels[..]));
    let marks: BTreeSet<char> = recipe.chars().filter(|c| c.is_ascii_punctuation()).collect();
    for mark in &marks {
        println!("{} at {:?}", mark, recipe.find(*mark));
    }

    // a test of a char
    println!("{:?}", recipe.split(|c| c == ',' || c == ';').count());
    println!("{:?}", recipe.split(|c: char| c.is_whitespace()).filter(|w| !w.is_empty()).collect::<Vec<_>>());
    println!("{:?}", recipe.split(char::is_whitespace).count());
    println!("{:?} {:?}", recipe.find(is_spice), recipe.trim_matches(is_spice));
    println!("{:?}", recipe.find(&is_spice));
    let wide = |c: char| c == 'm' || c == 'w';
    println!("{:?} {:?}", recipe.find(wide), recipe.rfind(&wide));
    let mut asked = 0;
    println!("{:?}", recipe.find(|c: char| {
        asked += 1;
        c == ';'
    }));
    println!("{}", asked);
    let boxed: Box<dyn Fn(char) -> bool> = Box::new(|c| c.is_ascii_punctuation());
    println!("{:?}", recipe.matches(boxed).collect::<String>());
    println!(
        "{} {:?} {} {} {:?}",
        pieces(recipe, |c| c == ' '),
        first_where(recipe, |c| c > 's'),
        by_pointer(recipe, is_spice),
        by_lent_test(recipe, &|c| c == 'z'),
        by_lent_generic(recipe, &char::is_alphabetic)
    );
    let mut turns = 0;
    println!("{:?}", by_changing_test(recipe, &mut |c| {
        turns += 1;
        c == 'e'
    }));
    println!("{} {}", turns, by_pointer(recipe, char::is_alphabetic));

    // a method that looks for something, as a value
    let has: fn(&str, char) -> bool = str::contains;
    println!("{}", has(recipe, 'y'));
    let words = ["salt", "sugar", "thyme"];
    println!("{:?}", words.iter().map(|word| word.starts_with("s")).collect::<Vec<_>>());

    // `join` puts text between texts
    let spices = vec!["salt", "pepper", "cumin"];
    println!("{}", spices.join(", "));
    let loud: Vec<String> = spices.iter().map(|spice| spice.to_uppercase()).collect();
    println!("{}", loud.join(" + "));
    let between = String::from(" | ");
    println!("{}", loud.join(&between));
    println!("{}", loud[1..].join(between.trim()));
    println!("{}", ["bay", "leaf"].join(""));
    println!("{}", spices.iter().rev().map(|spice| &spice[..2]).collect::<Vec<_>>().join("/"));
    let shelf: &[String] = &loud;
    println!("{}", shelf.join("-"));
    let lent_shelf = &spices;
    println!("{}", lent_shelf.join(";"));
    let shared = Rc::new(loud.clone());
    println!("{}", shared.join(","));
    let mut left = String::from("left");
    let mut right = String::from("right");
    let halves: Vec<&mut str> = vec![&mut left[..], &mut right[1..]];
    println!("{}", halves.join("/"));
    let rows = vec![vec!["a", "b"], vec!["c"]];
    println!("{:?}", rows.iter().map(|row| row.join("")).collect::<Vec<_>>().join(" "));
    println!("{:?} {:?}", rows.concat(), loud.concat());
    let mut late = Vec::new();
    late.push("first");
    late.push("last");
    println!("{}", late.join(" to "));
}
