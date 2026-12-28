// A `self` that is written with its type lends, borrows and moves as the
// short way of writing it does: `self: &Self` lends what it hands back,
// `self: &mut Self` borrows the whole of it to change, and `self: Self`
// takes the value.

struct Hold {
    cargo: Vec<u32>,
}

impl Hold {
    fn first(self: &Self) -> &u32 {
        &self.cargo[0]
    }

    fn stow(self: &mut Self, item: u32) {
        self.cargo.push(item);
    }

    fn unload(self: Self) -> Vec<u32> {
        self.cargo
    }
}

fn main() {
    let mut hold = Hold { cargo: vec![1] };
    let first = hold.first();
    hold.stow(2);
    println!("{}", first);

    let cargo = hold.unload();
    println!("{:?} {}", cargo, hold.cargo.len());
}
