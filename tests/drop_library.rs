// What the library throws away, it drops; and generic types drop what they hold.

use std::cell::Cell;
use std::cmp::Ordering;
use std::collections::HashMap;
use std::fmt::Debug;
use std::mem;
use std::rc::Rc;

#[derive(Debug, PartialEq)]
struct Cask(&'static str);

impl Drop for Cask {
    fn drop(&mut self) {
        println!("  {} emptied", self.0);
    }
}

struct Bung(&'static str);

impl Default for Bung {
    fn default() -> Bung {
        println!("  a bung is cut");
        Bung("new")
    }
}

impl Drop for Bung {
    fn drop(&mut self) {
        println!("  the {} bung is thrown away", self.0);
    }
}

// lots are compared by size alone, so two of a size can still be told apart
struct Lot {
    size: u32,
    tag: &'static str,
}

impl PartialEq for Lot {
    fn eq(&self, other: &Lot) -> bool {
        self.size == other.size
    }
}

impl Eq for Lot {}

impl PartialOrd for Lot {
    fn partial_cmp(&self, other: &Lot) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

impl Ord for Lot {
    fn cmp(&self, other: &Lot) -> Ordering {
        self.size.cmp(&other.size)
    }
}

impl Drop for Lot {
    fn drop(&mut self) {
        println!("  lot {} is knocked down", self.tag);
    }
}

fn lot(size: u32, tag: &'static str) -> Lot {
    Lot { size, tag }
}

// a generic type with a Drop of its own
struct Sling<T: Debug> {
    load: T,
}

impl<T: Debug> Drop for Sling<T> {
    fn drop(&mut self) {
        println!("  sling lowered with {:?}", self.load);
    }
}

fn weigh<T: Debug>(item: T) -> usize {
    let text = format!("{:?}", item);
    println!("  weighed {}", text);
    text.len()
}

fn pass_on<T>(item: T) -> T {
    item
}

trait Cargo {
    fn label(&self) -> String;
}

impl Cargo for Cask {
    fn label(&self) -> String {
        format!("cask of {}", self.0)
    }
}

struct Bale {
    weight: u32,
}

impl Cargo for Bale {
    fn label(&self) -> String {
        format!("bale of {} lb", self.weight)
    }
}

impl Drop for Bale {
    fn drop(&mut self) {
        println!("  bale of {} lb cut open", self.weight);
    }
}

enum Berth {
    Taken(Cask),
    Shared { fore: Cask, aft: Cask },
}

impl Drop for Berth {
    fn drop(&mut self) {
        match self {
            Berth::Taken(cask) => println!("  berth cleared of {}", cask.0),
            Berth::Shared { fore, aft } => println!("  berth cleared of {} and {}", fore.0, aft.0),
        }
    }
}

struct Hold {
    name: &'static str,
    first: Cask,
    second: Cask,
}

fn main() {
    println!("generic types and functions");
    {
        let sling = Sling { load: Cask("rum") };
        let n = weigh(Cask("brine"));
        println!("  {} characters", n);
        let kept = pass_on(Cask("oil"));
        println!("  kept {}", kept.0);
        let nested = Sling { load: vec![Cask("tar"), Cask("pitch")] };
        println!("  slings: {:?} and {}", sling.load, nested.load.len());
    }

    println!("behind a trait");
    {
        let manifest: Vec<Box<dyn Cargo>> =
            vec![Box::new(Cask("lime")), Box::new(Bale { weight: 90 }), Box::new(Cask("salt"))];
        for item in &manifest {
            println!("  {}", item.label());
        }
        let first: Box<dyn Cargo> = Box::new(Bale { weight: 40 });
        println!("  {}", first.label());
        drop(first);
        println!("  end of the block");
    }

    println!("an enum with a Drop of its own");
    {
        let one = Berth::Taken(Cask("ale"));
        let two = Berth::Shared { fore: Cask("pork"), aft: Cask("peas") };
        drop(one);
        println!("  one berth left");
        let _ = &two;
    }

    println!("the rest of a struct");
    {
        let old = Hold { name: "forward", first: Cask("flour"), second: Cask("rice") };
        let new = Hold { name: "after", first: Cask("sugar"), ..old };
        println!("  {} holds {} and {}", new.name, new.first.0, new.second.0);
        println!("  {} still has {}", old.name, old.first.0);
    }

    println!("options that choose");
    {
        let have = Some(Cask("cider"));
        let chosen = have.unwrap_or(Cask("water"));
        println!("  chose {}", chosen.0);
        let none: Option<Cask> = None;
        let fallback = none.unwrap_or(Cask("tea"));
        println!("  fell back on {}", fallback.0);
        let either = Some(Cask("mead")).or(Some(Cask("perry")));
        println!("  either: {:?}", either.as_ref().map(|cask| cask.0));
        let both = Some(Cask("sack")).and(Some(Cask("port")));
        println!("  both: {:?}", both.as_ref().map(|cask| cask.0));
        let small = Some(Cask("gin")).filter(|cask| cask.0.len() > 3);
        println!("  filtered: {}", small.is_none());
        let good: Result<Cask, Cask> = Ok(Cask("stout"));
        println!("  ok: {:?}", good.ok().map(|cask| cask.0));
        let bad: Result<Cask, Cask> = Err(Cask("dregs"));
        println!("  ok: {:?}", bad.ok().map(|cask| cask.0));
        let named = Some(Cask("claret")).ok_or(Cask("lees"));
        println!("  named: {}", named.is_ok());
        let mut slot = Some(Cask("hock"));
        slot.insert(Cask("malmsey"));
        println!("  slot refilled");
        let previous = slot.replace(Cask("canary"));
        println!("  replaced {:?}", previous.as_ref().map(|cask| cask.0));
        let kept = slot.get_or_insert(Cask("tokay")).0;
        println!("  the slot kept its {}", kept);
    }

    println!("more choosing");
    {
        let neither = Some(Cask("kvass")).xor(Some(Cask("kumis")));
        println!("  neither: {}", neither.is_none());
        let one = Some(Cask("toddy")).xor(None);
        println!("  one: {:?}", one.as_ref().map(|cask| cask.0));
        let nothing: Option<Cask> = None;
        let lost = nothing.and(Some(Cask("grog")));
        println!("  lost: {}", lost.is_none());
        let half = Some(Cask("negus")).zip(None::<Cask>);
        println!("  half: {}", half.is_none());
        let empty: Option<Cask> = None;
        let other_half = empty.zip(Some(Cask("flip")));
        println!("  other half: {}", other_half.is_none());
        let full = Some(Cask("shrub")).zip(Some(Cask("punch")));
        println!("  full: {}", full.is_some());
        let mapped = Some(Cask("bishop")).map_or(Cask("purl"), |cask| cask);
        println!("  mapped: {}", mapped.0);
        let absent: Option<Cask> = None;
        let defaulted = absent.map_or(Cask("caudle"), |cask| cask);
        println!("  defaulted: {}", defaulted.0);
        let fine: Result<Cask, Cask> = Ok(Cask("posset"));
        let sound = fine.unwrap_or(Cask("verjuice"));
        println!("  sound: {}", sound.0);
        let poor: Result<Cask, Cask> = Err(Cask("vinegar"));
        let made_do = poor.unwrap_or(Cask("small beer"));
        println!("  made do with {}", made_do.0);
        let which: Result<Cask, Cask> = Ok(Cask("syllabub"));
        println!("  no error: {}", which.err().is_none());
        let wrong: Result<Cask, Cask> = Err(Cask("bilge"));
        println!("  error: {:?}", wrong.err().map(|cask| cask.0));
        let unset: Result<u32, Cask> = Err(Cask("slops"));
        println!("  nought: {}", unset.unwrap_or_default());
    }

    println!("the larger and the smaller");
    {
        let larger = lot(3, "a").max(lot(5, "b"));
        println!("  the larger: {}", larger.tag);
        let smaller = lot(4, "c").min(lot(6, "d"));
        println!("  the smaller: {}", smaller.tag);
        let most = std::cmp::max(lot(8, "e"), lot(7, "f"));
        println!("  the most: {}", most.tag);
        let least = std::cmp::min(lot(1, "g"), lot(2, "h"));
        println!("  the least: {}", least.tag);
        // and the other way about
        let larger = lot(5, "q").max(lot(3, "r"));
        println!("  the larger: {}", larger.tag);
        let smaller = lot(6, "s").min(lot(4, "t"));
        println!("  the smaller: {}", smaller.tag);
        let most = std::cmp::max(lot(7, "u"), lot(8, "v"));
        println!("  the most: {}", most.tag);
        let least = std::cmp::min(lot(2, "w"), lot(1, "x"));
        println!("  the least: {}", least.tag);
        // of two the same size
        let first = lot(9, "i").max(lot(9, "j"));
        let second = lot(9, "k").min(lot(9, "l"));
        let third = std::cmp::max(lot(9, "m"), lot(9, "n"));
        let fourth = std::cmp::min(lot(9, "o"), lot(9, "p"));
        println!("  {} {} {} {}", first.tag, second.tag, third.tag, fourth.tag);
        // through references, nothing is given away
        let (near, far) = (lot(2, "q"), lot(3, "r"));
        let wider = (&near).max(&far);
        println!("  {} is the wider", wider.tag);
        let narrower = std::cmp::min(&near, &far);
        println!("  {} is the narrower", narrower.tag);
        let pick = |one: &Lot, other: &Lot| one.max(other).tag;
        println!("  {} again", pick(&near, &far));
    }

    println!("a row of casks");
    {
        let mut row = vec![Cask("a"), Cask("b"), Cask("c"), Cask("d"), Cask("e")];
        row.truncate(4);
        println!("  truncated to {}", row.len());
        row.retain(|cask| cask.0 != "b");
        println!("  retained {}", row.len());
        let taken = row.remove(0);
        println!("  removed {}", taken.0);
        row[0] = Cask("f");
        println!("  replaced the first");
        row.insert(0, Cask("g"));
        let swapped = row.swap_remove(0);
        println!("  swapped out {}", swapped.0);
        row.clear();
        println!("  cleared: {}", row.is_empty());
        row.push(Cask("h"));
        row.extend(vec![Cask("i"), Cask("j")]);
        let tail = row.split_off(1);
        println!("  split: {} and {}", row.len(), tail.len());
        let mut pairs = vec![Cask("k"), Cask("k"), Cask("l")];
        pairs.dedup();
        println!("  deduped to {}", pairs.len());
        let drained: Vec<&'static str> = pairs.drain(..).map(|cask| cask.0).collect();
        println!("  drained {:?}", drained);
    }

    println!("a store of casks");
    {
        let mut store: HashMap<&'static str, Cask> = HashMap::new();
        store.insert("x", Cask("first x"));
        store.insert("y", Cask("only y"));
        store.insert("x", Cask("second x"));
        println!("  two keys: {}", store.len());
        let old = store.insert("y", Cask("new y"));
        println!("  was {:?}", old.as_ref().map(|cask| cask.0));
        store.remove("x");
        println!("  x is gone");
        store.entry("y").or_insert(Cask("unwanted"));
        store.entry("z").or_insert(Cask("wanted z"));
        println!("  {} keys", store.len());
        store.retain(|key, _| *key != "z");
        println!("  kept {}", store.len());
        store.clear();
        println!("  cleared");
    }

    println!("cells and swaps");
    {
        let cell = Cell::new(Some(Cask("one")));
        cell.set(Some(Cask("two")));
        println!("  set");
        let out = cell.take();
        println!("  took {:?}", out.as_ref().map(|cask| cask.0));
        let mut left = Cask("left");
        let mut right = Cask("right");
        mem::swap(&mut left, &mut right);
        println!("  {} {}", left.0, right.0);
        let was = mem::replace(&mut left, Cask("middle"));
        println!("  {} replaced {}", left.0, was.0);
        let mut shelf = vec![Cask("m")];
        let emptied = mem::take(&mut shelf);
        println!("  {} {}", shelf.len(), emptied.len());
    }

    println!("copies of a pointer");
    {
        let shared = Rc::new(String::from("ballast"));
        let mut copies = vec![Rc::clone(&shared); 3];
        println!("  {} holders", Rc::strong_count(&shared));
        copies.resize(5, Rc::clone(&shared));
        println!("  {} holders", Rc::strong_count(&shared));
        copies.resize(2, Rc::clone(&shared));
        println!("  {} holders", Rc::strong_count(&shared));
        let none = vec![Rc::clone(&shared); 0];
        println!("  {} holders, {} of them here", Rc::strong_count(&shared), none.len());
        let array = [Rc::clone(&shared), Rc::clone(&shared)];
        let more = copies.to_vec();
        println!("  {} holders", Rc::strong_count(&shared));
        copies.extend_from_slice(&array);
        println!("  {} holders", Rc::strong_count(&shared));
        drop(more);
        drop(array);
        println!("  {} holders", Rc::strong_count(&shared));
        let again = copies.clone();
        println!("  {} holders", Rc::strong_count(&shared));
        drop(copies);
        println!("  {} holders, {}", Rc::strong_count(&shared), again.len());
    }

    println!("a default, where one is needed");
    {
        let fitted: Option<Bung> = Some(Bung("old"));
        let missing: Option<Bung> = None;
        let kept = fitted.unwrap_or_default();
        println!("  kept the {} one", kept.0);
        let made = missing.unwrap_or_default();
        println!("  made a {} one", made.0);
        let sound: Result<Bung, String> = Ok(Bung("sound"));
        let split: Result<Bung, String> = Err(String::from("split"));
        println!("  {} and {}", sound.unwrap_or_default().0, split.unwrap_or_default().0);
        let none: [Bung; 0] = [Bung("spare"); 0];
        println!("  {} spare", none.len());
    }

    println!("a Result lets go of the half that is not wanted");
    {
        let shared = Rc::new(String::from("ullage"));
        let lost: Result<u32, Rc<String>> = Err(Rc::clone(&shared));
        println!("  {} hold it", Rc::strong_count(&shared));
        println!("  {} litres, and {} holds it", lost.unwrap_or(5), Rc::strong_count(&shared));
        let lost: Result<u32, Rc<String>> = Err(Rc::clone(&shared));
        println!("  {:?}, and {} holds it", lost.ok(), Rc::strong_count(&shared));
        let found: Result<Rc<String>, u32> = Ok(Rc::clone(&shared));
        println!("  {:?}, and {} holds it", found.err(), Rc::strong_count(&shared));
        let lost: Result<u8, Rc<String>> = Err(Rc::clone(&shared));
        println!("  {} litres, and {} holds it", lost.unwrap_or_default(), Rc::strong_count(&shared));
        let both: Result<Vec<Rc<String>>, (Rc<String>, u8)> = Err((Rc::clone(&shared), 1));
        println!("  {} casks, and {} holds it", both.unwrap_or(Vec::new()).len(), Rc::strong_count(&shared));
        let kept: Result<Rc<String>, Rc<String>> = Ok(Rc::clone(&shared));
        let still = kept.unwrap_or(Rc::new(String::from("spare")));
        println!("  {} hold {}", Rc::strong_count(&shared), still);
    }

    println!("and hands the other half to a closure");
    {
        let full: Result<Cask, Cask> = Ok(Cask("mead"));
        let dry: Result<Cask, Cask> = Err(Cask("dregs"));
        let label = full.map_or(String::from("nothing"), |cask| {
            println!("  tasting the {}", cask.0);
            cask.0.to_uppercase()
        });
        println!("  {}", label);
        println!("  {}", dry.map_or(String::from("nothing"), |cask| cask.0.to_uppercase()));
        let gauged: Result<u32, Cask> = Ok(3);
        let poured = gauged.map_or(Cask("spare"), |litres| {
            println!("  measuring {}", litres);
            Cask("measured")
        });
        println!("  poured the {}", poured.0);
        let maybe: Option<u32> = Some(4);
        let drawn = maybe.map_or(Cask("standby"), |litres| {
            println!("  drawing {}", litres);
            Cask("drawn")
        });
        println!("  drew the {}", drawn.0);
        let full: Result<Cask, Cask> = Ok(Cask("perry"));
        println!("  {}", full.is_ok_and(|cask| cask.0.len() == 5));
        let dry: Result<Cask, Cask> = Err(Cask("lees"));
        println!("  {}", dry.is_ok_and(|cask| cask.0.len() == 4));
        let full: Result<Cask, Cask> = Ok(Cask("cider"));
        println!("  {}", full.is_err_and(|cask| cask.0.len() == 5));
        let dry: Result<Cask, Cask> = Err(Cask("must"));
        println!("  {}", dry.is_err_and(|cask| cask.0.len() == 4));
        let dry: Result<Cask, Cask> = Err(Cask("marc"));
        println!("  {}", dry.map_or_else(|bad| bad.0.len(), |good| good.0.len() * 10));
        let full: Result<Cask, Cask> = Ok(Cask("sack"));
        println!("  {}", full.map_or_else(|bad| bad.0.len(), |good| good.0.len() * 10));
    }
    println!("done");
}
