pub fn describe() -> String {
    let compass = super::Compass { bearing: 90 };
    format!("{} {compass:?}", module_path!())
}
