// `Infallible`, the error of what cannot fail, is a type as good as any other
// to a generic function.
use std::convert::Infallible;
use std::fmt::Display;
use std::str::FromStr;

fn said<E: Display>(error: E) -> String {
    format!("<{error}>")
}

fn read<T, E: Display>(text: &str, by: fn(&str) -> Result<T, E>) -> Result<T, String> {
    match by(text) {
        Ok(value) => Ok(value),
        Err(error) => Err(said(error)),
    }
}

fn parsed<T>(text: &str) -> Result<T, String>
where
    T: FromStr,
    T::Err: Display,
{
    read(text, T::from_str)
}

fn doubled(text: &str) -> Result<String, Infallible> {
    Ok(text.repeat(2))
}

fn main() {
    println!("{:?} {:?}", read("ab", doubled), parsed::<String>("cd"));
    println!("{:?} {:?}", parsed::<u8>("12"), parsed::<u8>("300"));
    println!("{:?}", "ef".parse::<String>().map_err(said));
    println!("{:?}", "gh".parse::<String>().map_err(|error| said(error)));
    let whole: Result<u64, _> = u64::try_from(7u8);
    let text = match whole {
        Ok(number) => number.to_string(),
        Err(error) => said(error),
    };
    println!("{text}");
}
