// What a file takes from others: a module from where `#[path]` says, and text,
// bytes, an expression or items by the three `include` macros. Each path is
// looked for beside the file that it is written in.
#[path = "charts/first.rs"]
mod approaches;
#[path = "charts/bay/mod.rs"]
mod bay;
// The same file twice is two modules.
#[path = "charts/deep/sounding.rs"]
mod north;
#[path = "./charts/deep/../deep/sounding.rs"]
pub(crate) mod south;
#[cfg_attr(any(unix, windows), path = "charts/system.rs")]
#[cfg_attr(not(any(unix, windows)), path = "charts/nowhere.rs")]
mod system;
// On a module that is written here, it is the folder of those inside.
#[path = "charts/drawer"]
mod drawer {
    pub mod top;
    pub mod left {
        #[path = "under.rs"]
        pub mod bottom;
    }
}

include!("charts/items.rs");

mod tables {
    include!("charts/marks.in");
}

const LEGEND: &str = include_str!("charts/legend.txt");
static STAMP: &[u8; 6] = include_bytes!("charts/stamp.bin");

macro_rules! text_of {
    ($name:literal) => {
        include_str!(concat!("charts/", $name, ".txt"))
    };
}

fn depth_at(tide: i32) -> i32 {
    let base = 4;
    include!("charts/depth.in")
}

fn main() {
    println!("{}", approaches::describe());
    println!("{}", bay::describe());
    println!("{} {}", north::take(3), south::take(4));
    println!("{:?} {:?}", north::Lead { feet: 1 }, south::whereabouts());
    println!("{}", system::name());
    println!("{} {}", drawer::top::what(), drawer::left::bottom::what());

    println!("{} {}", scale(3), FATHOM);
    println!("{:?} {}", Compass::default(), fathoms!(5));
    println!("{}", annex::describe());
    println!("{:?} {}", tables::MARKS, tables::MARKS.len());

    println!("{LEGEND:?} {}", LEGEND.lines().count());
    println!("{STAMP:?} {}", include_bytes!("charts/legend.txt").len());
    print!("{}", text_of!("legend"));
    println!(include_str!("charts/form.txt"), "sand", 7);
    println!("{}", concat!("<", include_str!("charts/form.txt"), ">").len());
    println!("{} {}", depth_at(2), depth_at(-9));
    println!("{}", hoisted_from_elsewhere!());
    if let [first, .., last] = include_bytes!("charts/stamp.bin") {
        println!("{first} {last}");
    }

    #[path = "charts/in_a_block.rs"]
    mod near;
    println!("{}", near::what());
}
