// What a closure is given is told by the other arguments: wherever it stands
// among them, and by what their types have.

trait Found {
    fn len(&self) -> usize;
}

#[derive(Debug, PartialEq)]
struct Span(usize, usize);
struct Nothing;

impl Found for Span {
    fn len(&self) -> usize {
        self.1 - self.0
    }
}

impl Found for Nothing {
    fn len(&self) -> usize {
        0
    }
}

trait Finder {
    type Found: Found;
    fn room(&self) -> Self::Found;
    fn find(&self, text: &str, into: &mut Self::Found) -> bool;

    fn each<F>(&self, text: &str, into: &mut Self::Found, mut then: F) -> usize
    where
        F: FnMut(&Self::Found) -> bool,
    {
        let mut count = 0;
        while self.find(text, into) {
            count += 1;
            if !then(into) {
                break;
            }
        }
        count
    }
}

// A finder that is lent finds what it finds.
impl<'a, M: Finder> Finder for &'a M {
    type Found = M::Found;
    fn room(&self) -> Self::Found {
        (*self).room()
    }
    fn find(&self, text: &str, into: &mut Self::Found) -> bool {
        (*self).find(text, into)
    }
}

struct Letter(char);

impl Finder for Letter {
    type Found = Span;
    fn room(&self) -> Span {
        Span(0, 0)
    }
    fn find(&self, text: &str, into: &mut Span) -> bool {
        match text[into.1..].find(self.0) {
            Some(at) => {
                *into = Span(into.1 + at, into.1 + at + self.0.len_utf8());
                true
            }
            None => false,
        }
    }
}

struct Never;

impl Finder for Never {
    type Found = Nothing;
    fn room(&self) -> Nothing {
        Nothing
    }
    fn find(&self, _: &str, _: &mut Nothing) -> bool {
        false
    }
}

// Room for what is found, made when it is first needed.
struct Space<M: Finder> {
    found: M::Found,
    lengths: Vec<usize>,
}

struct Counter<M: Finder> {
    space: Option<Space<M>>,
}

impl<M: Finder> Counter<M> {
    fn count(&mut self, finder: &M, text: &str) -> Result<usize, String> {
        let &mut Space {
            ref mut found,
            ref mut lengths,
        } = self.space(finder)?;
        lengths.clear();
        let count = gone_through(finder, text, found, lengths, |found, lengths| {
            lengths.push(found.len());
            true
        });
        Ok(count)
    }

    fn space(&mut self, finder: &M) -> Result<&mut Space<M>, String> {
        if self.space.is_none() {
            self.space = Some(Space {
                found: finder.room(),
                lengths: vec![],
            });
        }
        self.space.as_mut().ok_or("no room".to_string())
    }
}

fn gone_through<M, F>(
    finder: M,
    text: &str,
    found: &mut M::Found,
    lengths: &mut Vec<usize>,
    mut then: F,
) -> usize
where
    M: Finder,
    F: FnMut(&M::Found, &mut Vec<usize>) -> bool,
{
    finder.each(text, found, |found| then(found, lengths))
}

fn first<M: Finder, R, F: FnOnce(M::Found, bool) -> R>(finder: M, text: &str, then: F) -> R {
    let mut found = finder.room();
    let there = finder.find(text, &mut found);
    then(found, there)
}

fn measured<T, F: Fn(&T) -> usize>(measure: F, thing: T) -> usize {
    measure(&thing)
}

fn main() {
    let mut counter = Counter { space: None };
    println!("{:?}", counter.count(&Letter('é'), "été et thé"));
    println!("{:?}", counter.space.map(|space| space.lengths));
    let mut counter = Counter { space: None };
    println!("{:?}", counter.count(&Never, "never"));

    println!("{}", first(Letter('b'), "abc", |span, _| span.0));
    println!(
        "{}",
        first(&Letter('c'), "abc", |span, there| span.1 * there as usize)
    );
    println!(
        "{}",
        first(&&Never, "abc", |none, there| none.len() == 0 && !there)
    );

    println!("{}", measured(|word| word.len(), "lintel".to_string()));
    println!(
        "{}",
        measured(|pair| pair.0 + pair.1.len(), (4usize, "four"))
    );
    println!(
        "{}",
        measured(|row| row.iter().map(|n| n * 2).sum(), vec![1, 2, 3])
    );
}
