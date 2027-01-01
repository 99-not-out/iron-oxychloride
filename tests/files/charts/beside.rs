pub fn describe() -> String {
    format!("{} {}", module_path!(), file!().rsplit("charts/").next().unwrap())
}
