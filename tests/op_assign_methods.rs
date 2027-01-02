// The operators of a number, called by the names of their methods.
use std::num::Wrapping;
use std::ops::*;
use std::time::Duration;

fn folded<T: Copy + BitXorAssign + Default>(all: &[T]) -> T {
    let mut sum = T::default();
    for &one in all {
        sum.bitxor_assign(one);
    }
    sum
}

struct Flags {
    bits: [u8; 2],
}

fn main() {
    let mut depth = 12_usize;
    depth.bitand_assign(10);
    depth.bitor_assign(1);
    depth.bitxor_assign(3);
    println!("{depth}");
    depth.add_assign(4);
    depth.sub_assign(&2);
    depth.mul_assign(3);
    depth.div_assign(2);
    depth.rem_assign(8);
    println!("{depth}");
    depth.shl_assign(4_u8);
    depth.shr_assign(1);
    println!("{depth} {}", depth.add(1).mul(2).bitand(0xff));

    let mut flags = Flags { bits: [1, 2] };
    flags.bits[1].bitor_assign(0x80);
    let first = &mut flags.bits[0];
    first.shl_assign(3);
    AddAssign::add_assign(first, 1);
    println!("{:?}", flags.bits);

    let mut fair = true;
    fair.bitand_assign(false);
    fair.bitor_assign(true);
    println!("{fair} {} {}", fair.bitxor(true), fair.not());
    let mut draught = 1.5_f64;
    draught.mul_assign(3.0);
    u32::add_assign(&mut 1, 2);
    println!("{draught} {} {}", draught.neg(), folded(&[1_u16, 2, 7]));

    // what is no number, and has them as well
    let mut name = String::from("fore");
    name.add_assign("mast");
    let mut round = Wrapping(250_u8);
    round.add_assign(Wrapping(10));
    round.shl_assign(3);
    let mut watch = Duration::from_secs(4);
    watch.mul_assign(3);
    watch.sub_assign(Duration::from_secs(2));
    println!("{name} {round} {watch:?}");
}
