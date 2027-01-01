// A path through an associated type that leads to nothing: no such type, no
// such function of it, and a type that is two steps away.

trait Unit {
    const TEN: u32;
}

trait Scale {
    type Unit: Unit;
}

trait Gauge {
    type Scale: Scale;
    type Unit: Unit;

    fn of_itself() -> u32 {
        Self::Until::TEN
    }
}

struct Staff;

impl Staff {
    fn of_its_own() -> u32 {
        Self::Unit::TEN
    }
}

fn no_such_type<G: Gauge>() -> u32 {
    G::Units::TEN
}

fn no_such_function<G: Gauge>() -> u32 {
    G::Unit::twenty()
}

fn no_such_constant<G: Gauge>() -> u32 {
    G::Unit::TWENTY
}

fn two_steps<G: Gauge>() -> u32 {
    G::Scale::Unit::TEN
}

fn main() {
    println!("{}", Staff::of_its_own());
}
