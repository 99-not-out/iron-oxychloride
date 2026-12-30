// What a gap is filled with may be a brace: the character before `<`, `^` or `>` is the
// fill, whatever it is, and a `}` there closes nothing.

fn ruled(depth: usize, label: &str) -> String {
    format!("{0:{<1$}{2}{0:}<1$}", "", depth, label)
}

fn main() {
    let rungs = vec![4, 9];
    println!("[{0:{<1$}{2:?}{0:}<1$}]", "", 3, rungs);
    println!("[{:{>6}]", 12);
    println!("[{:}^7}]", "ab");
    println!("[{:{<5}]", 'x');
    println!("[{0:}>3}{0:{<3}]", 7);
    let wide = 6;
    println!("[{:}<wide$}]", 1.5);
    println!("[{:{^+8.2}]", 2.25);
    println!("[{:}>+5}] [{:{<#6x}]", 8, 255);
    for depth in 0..3 {
        println!("{}", ruled(depth, "leaf"));
    }
    // a brace that is written twice is still one brace of the text
    println!("{{{:}>4}}} {{{:{<4}}}", 1, 2);
}
