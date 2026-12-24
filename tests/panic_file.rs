// A file that is not there, and a program that did not expect that.

use std::fs::File;
use std::io::Read;

fn main() {
    println!("looking for the chart");
    let mut chart = match File::open("chart.txt") {
        Ok(file) => file,
        Err(why) => panic!("no chart to steer by: {}", why),
    };
    let mut text = String::new();
    chart.read_to_string(&mut text).unwrap();
    println!("found it: {}", text);
}
