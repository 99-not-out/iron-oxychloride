// Items, among those of the file that includes them.
const FATHOM: u32 = 6;

mod annex;

macro_rules! fathoms {
    ($n:expr) => {
        $n * FATHOM
    };
}

#[derive(Debug, Default)]
struct Compass {
    bearing: u16,
}

fn scale(n: u32) -> String {
    format!("{} at {}:{}", fathoms!(n), file!().rsplit("charts/").next().unwrap(), line!())
}
