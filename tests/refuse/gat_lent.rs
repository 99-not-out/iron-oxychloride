// What is given for the time of a loan, `Self::Frame<'_>`, holds the loan for
// as long as it is used: as the impl says it in full, and as the trait says it
// where the type is a parameter.

trait Reel {
    type Frame<'a>
    where
        Self: 'a;

    fn wind(&mut self) -> Self::Frame<'_>;

    fn at<'a>(&'a self, turn: usize) -> Self::Frame<'a>
    where
        Self: Sized;
}

struct Film {
    shots: Vec<String>,
    turn: usize,
}

impl Reel for Film {
    type Frame<'a> = &'a str;

    fn wind(&mut self) -> Self::Frame<'_> {
        self.turn += 1;
        &self.shots[self.turn - 1]
    }

    fn at<'a>(&'a self, turn: usize) -> Self::Frame<'a> {
        &self.shots[turn]
    }
}

fn film() -> Film {
    Film {
        shots: vec!["dawn".to_string(), "noon".to_string()],
        turn: 0,
    }
}

fn wound_twice() {
    let mut film = film();
    let first = film.wind();
    let second = film.wind();
    println!("{first} {second}");
}

fn wound_while_seen() {
    let mut film = film();
    let seen = film.at(1);
    film.wind();
    println!("{seen}");
}

fn given_away() {
    let film = film();
    let seen = film.at(0);
    drop(film);
    println!("{seen}");
}

fn main() {
    wound_twice();
    wound_while_seen();
    given_away();
}
