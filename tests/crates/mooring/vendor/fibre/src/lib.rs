//! What only the macro needs.

/// How a sum is written.
pub struct Twist {
    pub between: &'static str,
}

/// A hard twist has a space on each side.
pub fn twist(turns: f64) -> Twist {
    Twist {
        between: if turns > 1.5 { " + " } else { "+" },
    }
}

/// The names before each `:` in `bow: u32, stern: u32`.
pub fn names(fields: &str) -> Vec<String> {
    fields
        .split(',')
        .filter_map(|field| field.split_once(':'))
        .map(|(name, _)| name.trim().to_string())
        .collect()
}
