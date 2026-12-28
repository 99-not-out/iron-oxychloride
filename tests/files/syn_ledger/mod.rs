#!/usr/bin/env clrust
// (see syn_text_in_a_module.rs)

pub fn page() -> &'static str {
    "debit
credit"
}

pub fn ruled() -> u32 {
    line!()
}
