// A `$name` in what a rule writes, where the rule's pattern has no variable
// of that name, is written as it stands: a `$` and a word. Where the two
// come up when something else was to come, rustc says that there is no such
// variable: unless they are in round or curly brackets there, and then it
// says what was to come. And where nothing more was to come, it says that
// they are ignored.

// Where an expression begins, and further into one.
macro_rules! laid_up {
    ($hull:expr) => {
        $hul + 1
    };
}

fn afloat() -> u32 {
    laid_up!(4)
}

macro_rules! careened {
    ($hull:expr) => {
        $hull * $draft as u32
    };
}

fn scraped() -> u32 {
    careened!(4)
}

// Where a type was to come, and a condition, and a name after `::`.
macro_rules! surveyed {
    ($hull:expr) => {
        $hull as $tonnage
    };
}

fn measured() -> u32 {
    surveyed!(4)
}

macro_rules! holed {
    ($hull:expr) => {
        if $sinking { $hull } else { 0 }
    };
}

fn pumped() -> u32 {
    holed!(4)
}

macro_rules! classed {
    ($hull:expr) => {
        u32::$rating($hull)
    };
}

fn rated() -> u32 {
    classed!(4)
}

// In square brackets, and in angle ones.
macro_rules! planked {
    ($hull:expr) => {
        [$hull, $garboard][0]
    };
}

fn strakes() -> u32 {
    planked!(4)
}

macro_rules! timbered {
    ($hull:expr) => {
        Vec::<$oak>::new().len() as u32 + $hull
    };
}

fn frames() -> u32 {
    timbered!(4)
}

// In round brackets and in curly ones it is the thing that was to come
// which is said.
macro_rules! caulked {
    ($hull:expr) => {
        ($hull + $oakum)
    };
}

fn seams() -> u32 {
    caulked!(4)
}

macro_rules! payed {
    ($hull:expr) => {{
        let pitch: $kettle = $hull;
        pitch
    }};
}

fn pitched() -> u32 {
    payed!(4)
}

macro_rules! coppered {
    ($hull:expr) => {
        u32::max($hull, $sheathing)
    };
}

fn sheathed() -> u32 {
    coppered!(4)
}

// After an expression that is whole, the two are what is left over.
macro_rules! launched {
    ($hull:expr) => {
        $hull $cradle
    };
}

fn ways() -> u32 {
    launched!(4)
}

// The word may be one that Rust keeps for itself, or a raw one. And only the
// first of two such is said.
macro_rules! fitted {
    ($hull:expr) => {
        $fn + $hull
    };
}

fn masts() -> u32 {
    fitted!(4)
}

macro_rules! ballasted {
    ($hull:expr) => {
        $r#keel + $hull + $bilge
    };
}

fn trimmed() -> u32 {
    ballasted!(4)
}

// The statements that a macro writes, and the items.
macro_rules! docked {
    ($hull:expr) => {
        let draught = $depth;
    };
}

fn dry() {
    docked!(4);
}

macro_rules! shored_up {
    ($hull:expr) => {
        let $prop = $hull;
    };
}

fn propped() {
    shored_up!(4);
}

macro_rules! registered {
    ($port:ident) => {
        fn $harbour() -> u32 {
            1
        }
    };
}

registered!(whitby);

macro_rules! tonnage {
    ($port:ident) => {
        const BURTHEN: $measure = 280;
    };
}

tonnage!(whitby);

// What stands where a pattern does.
macro_rules! flagged {
    () => {
        $ensign
    };
}

fn colours(hoist: u32) -> u32 {
    match hoist {
        flagged!() => 1,
        _ => 2,
    }
}

// The `$` and the word that the call hands over.
macro_rules! chartered {
    ($first:tt $second:tt) => {
        1 + $first $second
    };
}

fn hired() -> u32 {
    chartered!($ owner)
}

// And `$` before what is no word: rustc makes a word of its own of that.
macro_rules! condemned {
    ($hull:expr) => {
        $hull + $9
    };
}

fn broken_up() -> u32 {
    condemned!(4)
}

macro_rules! hulked {
    ($hull:expr) => {
        $hull $"moored"
    };
}

fn stripped() -> u32 {
    hulked!(4)
}

// After a `.` rustc says first that the `$` is not what was to come there,
// and then that it is left over.
macro_rules! rigged {
    ($hull:expr) => {
        $hull.$spar()
    };
}

fn sparred() -> u32 {
    rigged!(4)
}

// `return` has nothing after it where a `$` comes: so that is left over too.
macro_rules! struck {
    ($hull:expr) => {
        return $colours
    };
}

fn hauled_down() {
    struck!(4)
}

// A `$` that no word follows is the name of nothing, and what was to come
// there is what is said: of one that the macro has, and of one that the call
// handed in.
macro_rules! unrigged {
    ($hull:expr) => {
        $hull + $
    };
}

fn laid_up() -> u32 {
    unrigged!(4)
}

macro_rules! towed {
    ($($warp:tt)*) => {
        4 + $($warp)*
    };
}

fn in_tow() -> u32 {
    towed!($ +)
}

fn cast_adrift() -> u32 {
    towed!($)
}

fn main() {
    println!("{}", afloat());
}
