// What an impl says of an associated type may be asked before the impl is
// written: by a `type` alias, by another impl, by what an impl is for.
trait Shade {
    type Tone;
    const DEPTH: u8 = 1;
}

trait Mix<With> {
    type Made;
}

trait Weigh {
    fn weigh(&self) -> usize;
}

type InkTone = <Ink as Shade>::Tone;
type Tones = Vec<InkTone>;
type OfPaper = <Paper as Shade>::Tone;
type Mixed<With> = <() as Mix<With>>::Made;
type Twice<A, B> = <A as Mix<B>>::Made;
type Words = <Vec<String> as IntoIterator>::Item;

impl Weigh for InkTone {
    fn weigh(&self) -> usize {
        *self as usize - 'a' as usize
    }
}

impl Weigh for <Paper as Shade>::Tone {
    fn weigh(&self) -> usize {
        self.len()
    }
}

struct Ink;
struct Paper;

// Paper's is made of Ink's, which comes after it
impl Shade for Paper {
    type Tone = Vec<<Ink as Shade>::Tone>;
    const DEPTH: u8 = <Ink as Shade>::DEPTH + 1;
}

impl Shade for Ink {
    type Tone = char;
}

impl<With> Mix<With> for () {
    type Made = (With, Vec<With>);
}

impl Mix<u8> for Ink {
    type Made = Paper;
}

impl Mix<char> for Ink {
    type Made = Mixed<u8>;
}

struct Chart {
    tone: InkTone,
    rest: Tones,
    mixed: Mixed<InkTone>,
}

fn mixed<T: Clone>(what: T) -> Mixed<T> {
    (what.clone(), vec![what; 2])
}

fn heaviest<T>(all: &[T]) -> usize
where
    T: Weigh,
{
    all.iter().map(Weigh::weigh).max().unwrap_or(0)
}

fn main() {
    let chart = Chart {
        tone: 'c',
        rest: vec!['a', 'b'],
        mixed: mixed('z'),
    };
    println!("{} {:?} {:?}", chart.tone, chart.rest, chart.mixed);
    println!("{} {}", chart.tone.weigh(), heaviest(&chart.rest));
    let paper: OfPaper = vec!['x'; 3];
    println!("{} {}", paper.weigh(), <Paper as Shade>::DEPTH);
    let one: Twice<Ink, char> = mixed(7);
    let _two: Twice<Ink, u8> = Paper;
    println!("{one:?} {:?}", mixed("m"));
    let words: Words = String::from("w");
    println!("{words}");
}
