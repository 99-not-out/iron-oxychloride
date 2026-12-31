use yard::Drawer;

fn main() {
    println!("{}", yard::about());
    println!("{:?} {}", yard::versions(), yard::where_it_is());
    println!("{:?}", bolt::features());
    println!("{:?}", yard::riveted(3));
    let drawer = Drawer::default();
    println!("{drawer:?} {:?}", drawer.fits(6.5));
    println!("{}", bolt::kind!(2 | 3 => 'x')(9));
    #[cfg(feature = "hoist")]
    {
        use yard::lifting::*;
        let mut crane = Crane::with(2);
        println!("{:?} {:?} {:?}", crane.lift(1), crane.lift(3), crane.lift(4));
        println!("{} {:?}", said(&crane.bolts.len()), made());
    }
    println!(
        "{}",
        if cfg!(feature = "quiet") {
            "quiet"
        } else {
            module_path!()
        }
    );
}

#[cfg(test)]
mod tests {
    #[test]
    fn a_program_has_tests() {
        assert_eq!(yard::where_it_is(), "yard");
    }
}
