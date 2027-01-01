// (reached by `#[path]`: so the modules that it declares are beside it, and
// not in a folder of its name)
mod beside;

#[macro_export]
macro_rules! hoisted_from_elsewhere {
    () => {
        // the path is where the call is, and not where the macro is
        include_str!("charts/legend.txt").len()
    };
}

pub fn describe() -> String {
    let own = include_str!("legend.txt");
    format!("{} {} {} {}", module_path!(), file!().rsplit("charts/").next().unwrap(), own.len(), beside::describe())
}
