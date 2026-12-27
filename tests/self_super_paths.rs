// A path may say `self` and then climb: `self::super::thing` is `super::thing`.

fn tally(marks: &[u32]) -> u32 {
    marks.iter().sum()
}

const LIMIT: u32 = 50;

mod yard {
    pub const LIMIT: u32 = 20;

    pub fn tally(marks: &[u32]) -> u32 {
        marks.len() as u32
    }

    pub mod shed {
        use self::super::tally as counted;
        use self::super::super::tally as summed;

        pub struct Rack {
            pub pegs: u32,
        }

        pub fn both(marks: &[u32]) -> (u32, u32) {
            (counted(marks), summed(marks))
        }

        pub fn limits() -> (u32, u32) {
            (self::super::LIMIT, self::super::super::LIMIT)
        }

        pub fn spare(rack: &self::Rack) -> u32 {
            self::super::LIMIT - rack.pegs
        }

        pub mod loft {
            use self::super::Rack;

            pub fn full() -> Rack {
                Rack { pegs: self::super::super::LIMIT }
            }

            pub fn over(marks: &[u32]) -> bool {
                self::super::super::super::tally(marks) > self::super::super::super::LIMIT
            }
        }
    }
}

fn main() {
    let marks = [8, 15, 30];
    println!("{:?}", yard::shed::both(&marks));
    println!("{:?}", yard::shed::limits());
    let rack = yard::shed::loft::full();
    println!("{} {}", rack.pegs, yard::shed::spare(&yard::shed::Rack { pegs: 6 }));
    println!("{} {}", yard::shed::loft::over(&marks), yard::shed::loft::over(&marks[..2]));
    println!("{}", self::tally(&marks) + self::yard::tally(&marks));
}
