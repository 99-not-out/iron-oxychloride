// An alias of what no impl says is no mistake by itself: it is one where it is
// used, and so is such a type where it is written out. Here, in a signature.
trait Shade {
    type Tone;
}

trait Mix<With> {
    type Made;
}

struct Ink;
struct Paper;

impl Shade for Paper {
    type Tone = char;
}

impl Mix<u8> for Ink {
    type Made = u8;
}

type Unused = <Ink as Shade>::Tone;
type PaperTone = <Paper as Shade>::Tone;

fn painted(tone: PaperTone) -> PaperTone {
    tone
}

fn mixed(with: <Ink as Mix<char>>::Made) {}

fn main() {
    painted('a');
}
