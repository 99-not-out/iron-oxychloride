// The watch below, which keeps the log with the macro of the file above it:
// and has one of its own for that file to call.


macro_rules! relieved {
    () => {
        (file!().ends_with("log_book.rs"), line!(), column!(), module_path!())
    };
}

pub fn kept() -> (bool, bool, u32, &'static str) {
    entry!()
}

pub fn below() -> bool {
    file!().ends_with("watch/mod.rs")
}
