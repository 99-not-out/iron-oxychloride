// Text at its edges: a pattern that is the empty string is found between
// every two characters and at both ends, and `lines` takes a carriage
// return away only where a newline follows it.

fn gaps(text: &str) {
    println!("--- {:?}", text);
    println!("replace  {:?}", text.replace("", "|"));
    println!("matches  {:?} {}", text.matches("").collect::<Vec<_>>(), text.matches("").count());
    println!("split    {:?}", text.split("").collect::<Vec<_>>());
    println!("rsplit   {:?}", text.rsplit("").collect::<Vec<_>>());
    println!("splitn   {:?} {:?}", text.splitn(2, "").collect::<Vec<_>>(), text.splitn(3, "").collect::<Vec<_>>());
    println!("find     {:?} {:?}", text.find(""), text.rfind(""));
    println!("has      {} {} {}", text.contains(""), text.starts_with(""), text.ends_with(""));
    println!("strip    {:?} {:?}", text.strip_prefix(""), text.strip_suffix(""));
    println!("once     {:?} {:?}", text.split_once(""), text.rsplit_once(""));
    println!("trim     {:?} {:?}", text.trim_start_matches(""), text.trim_end_matches(""));
}

fn spaced(word: &str) -> String {
    word.replace("", " ").trim().to_string()
}

fn main() {
    gaps("tin");
    gaps("");
    gaps("z");
    gaps("née 水");

    // put to use
    println!("{}", spaced("WIDE"));
    println!("{}", "2026".replace("", ".."));
    let ticks = "abcde".matches("").count() - 1;
    println!("{} letters", ticks);
    let mut boxed = String::from("row");
    boxed = boxed.replace("", "+");
    boxed.push('!');
    println!("{}", boxed);
    let none = String::new();
    println!("{:?} {:?}", none.replace("", "only"), none.matches("").collect::<Vec<&str>>());

    // patterns that are not empty are as they were
    println!("{:?} {:?}", "a-b-c".replace("-", ""), "aaaa".replace("aa", "b"));
    println!("{:?} {:?}", "aaaaa".matches("aa").collect::<Vec<_>>(), "banana".matches("an").count());
    println!("{:?} {:?}", "tin".replace('i', "o"), "tin can".replace(char::is_whitespace, ""));
    println!("{:?}", "one, two,three".replace(", ", ",").split(',').collect::<Vec<_>>());

    // lines, and the carriage returns in them
    let texts = [
        "plain\nlines\n",
        "dos\r\nlines\r\n",
        "left\r",
        "kept\rinside\nnext",
        "two\r\r\nreturns",
        "\r\n",
        "\r",
        "\n\rafter",
        "last\r\nline\r",
        "blank\n\n",
        "",
        "\n",
        "ends\n\r\n",
        "a\r\nb\r\n\r\n",
        "\r\r",
    ];
    for text in texts {
        println!("{:?} -> {:?}", text, text.lines().collect::<Vec<_>>());
    }
    let report = String::from("name\tqty\r\nnail\t40\r\nscrew\t12\r");
    for (number, line) in report.lines().enumerate() {
        let cells: Vec<&str> = line.split('\t').collect();
        println!("{} {:?} {}", number, cells, line.len());
    }
    println!("{:?}", "x\r\ny\r".lines().rev().collect::<Vec<_>>());
    println!("{:?}", "x\r\ny\r".lines().map(|l| l.ends_with('\r')).collect::<Vec<_>>());
}
