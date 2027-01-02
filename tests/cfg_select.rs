// `cfg_select!` takes the first of its arms whose condition holds, and nothing
// that another arm names has to be there.
cfg_select! {
    windows => {
        fn system() -> &'static str { "windows" }
    }
    any(unix, target_os = "wasi") => {
        fn system() -> &'static str { "unix" }
        const ROOT: char = '/';
    }
    _ => {
        compile_error!("there is nothing for this system");
    }
}

struct Lamp;

impl Lamp {
    cfg_select! {
        feature = "bright" => {
            fn candles(&self) -> u32 { 900 }
        }
        _ => {
            fn candles(&self) -> u32 { 60 }
        }
    }
}

macro_rules! width {
    ($($bits:literal)*) => {
        cfg_select! {
            $(target_pointer_width = $bits => $bits,)*
            _ => "another",
        }
    };
}

fn main() {
    println!("{} {ROOT} {}", system(), Lamp.candles());
    let bytes = cfg_select! {
        target_pointer_width = "16" => 2,
        not(any(target_pointer_width = "32", target_pointer_width = "16")) => { 4 + 4 }
        _ => { nobody::has_this("at all") }
    };
    println!("{bytes} {}", width!("16" "32" "64"));
    cfg_select! {
        all(unix, not(windows)) => {
            let mut told = String::from("one");
            told.push('!');
            println!("{told}");
        }
        true => {}
    }
    println!("{}", std::cfg_select! { false => 1, true => 2, _ => 3 });
}
