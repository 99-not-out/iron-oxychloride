#[derive(Debug)]
pub struct Lead {
    pub feet: u8,
}

pub fn take(feet: u8) -> String {
    format!("{} {:?}", module_path!(), Lead { feet })
}

pub fn whereabouts() -> &'static str {
    file!().rsplit("charts/").next().unwrap()
}
