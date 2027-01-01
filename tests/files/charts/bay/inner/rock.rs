pub fn describe() -> String {
    format!("{} at {}:{}", module_path!(), file!().rsplit("charts/").next().unwrap(), line!())
}
