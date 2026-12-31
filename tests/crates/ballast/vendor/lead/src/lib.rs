pub fn cast() -> String {
    let (n, version) = sand::scoop();
    let sort = if cfg!(feature = "pellets") {
        "shot"
    } else {
        "a pig"
    };
    format!("{} in mould {} of sand {}", sort, n, version)
}
