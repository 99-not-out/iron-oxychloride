// An alias of what no impl says, used in a function: it is said where it is used.
trait Shade {
    type Tone;
}

struct Ink;
struct Paper;

impl Shade for Paper {
    type Tone = char;
}

type InkTone = <Ink as Shade>::Tone;
type PaperTone = <Paper as Shade>::Tone;

fn main() {
    let paper: PaperTone = 'a';
    let tone: InkTone;
}
