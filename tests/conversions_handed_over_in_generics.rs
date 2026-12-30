// A conversion that is handed over by its name, in the body of something
// generic: it is the one of the type that the body is compiled for.

#[derive(Debug, Clone, PartialEq)]
struct Knots(f64);

impl From<i32> for Knots {
    fn from(whole: i32) -> Knots {
        Knots(whole as f64 * 1.5)
    }
}

impl From<&str> for Knots {
    fn from(text: &str) -> Knots {
        Knots(text.len() as f64)
    }
}

fn mean<T: Into<f64> + Copy>(values: &[T]) -> f64 {
    let sum: f64 = values.iter().copied().map(Into::into).sum();
    sum / values.len() as f64
}

fn mean_by_type<T: Into<f64> + Copy>(values: &[T]) -> f64 {
    let sum: f64 = values.iter().copied().map(T::into).sum();
    sum / values.len() as f64
}

fn mean_said<T: Into<f64> + Copy>(values: &[T]) -> f64 {
    values.iter().copied().map(Into::<f64>::into).sum::<f64>() / values.len() as f64
}

fn speeds<T: Into<Knots>>(values: Vec<T>) -> Vec<Knots> {
    values.into_iter().map(Into::into).collect()
}

fn shown<T: Into<Knots>>(values: Vec<T>) {
    let all: Vec<_> = values.into_iter().map(Into::into).collect();
    println!("{all:?}");
}

fn fastest<T>(values: Vec<T>) -> f64
where
    Knots: From<T>,
{
    values
        .into_iter()
        .map(Knots::from)
        .map(|k| k.0)
        .fold(0.0, f64::max)
}

fn letters<S: AsRef<str>>(names: &[S]) -> usize {
    names.iter().map(AsRef::as_ref).map(|name| name.len()).sum()
}

fn longest<S: AsRef<str>>(names: &[S]) -> Option<&str> {
    names
        .iter()
        .map(AsRef::as_ref)
        .max_by_key(|name| name.len())
}

fn spoken<S: AsRef<str>>(names: Vec<S>) -> Vec<String> {
    names
        .iter()
        .map(AsRef::as_ref)
        .filter(|name| !name.is_empty())
        .map(|name| name.to_uppercase())
        .collect()
}

fn joined<S: AsRef<str>>(names: &[S]) -> String {
    names.iter().map(S::as_ref).collect::<String>()
}

fn main() {
    println!("{} {}", mean(&[1i32, 2]), mean(&[1.5f32, 2.5]));
    println!("{} {}", mean_by_type(&[1u8, 2]), mean_said(&[3i16, 4]));
    println!(
        "{:?} {:?}",
        speeds(vec![2, 4]),
        speeds(vec!["gust", "squall"])
    );
    shown(vec![2]);
    shown(vec!["calm"]);
    shown(vec![Knots(0.5)]);
    println!("{} {}", fastest(vec![1, 3]), fastest(vec!["gale"]));
    println!(
        "{} {}",
        letters(&["fore", "aft"]),
        letters(&[String::from("bow")])
    );
    println!(
        "{:?} {:?}",
        longest(&["fore", "aft"]),
        longest(&[String::from("bow")])
    );
    println!(
        "{:?} {:?}",
        spoken(vec!["fore", ""]),
        spoken(vec![String::from("aft")])
    );
    println!(
        "{} {}",
        joined(&["fore", "aft"]),
        joined(&[String::from("bow")])
    );
}
