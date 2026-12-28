// One long run of updates to the cells of an array, as the rounds of a cipher
// or the taps of a filter are written. A function like this has to compile in
// a moment: it once took minutes, all of them spent in the Lisp compiler.

macro_rules! stir {
    ($a:expr, $b:expr, $c:expr) => {
        $a = $a.wrapping_mul(31).wrapping_add($b);
        $b = ($b ^ $c).rotate_left(5);
        $c = $c.wrapping_sub($a) ^ 0x9e37;
        $a = ($a ^ $b).rotate_right(3);
    };
}

fn churn(cells: &mut [u32; 12]) {
    for _ in 0..4 {
        stir!(cells[0], cells[4], cells[8]);
        stir!(cells[1], cells[9], cells[3]);
        stir!(cells[2], cells[2], cells[10]);
        stir!(cells[3], cells[7], cells[5]);
        stir!(cells[4], cells[0], cells[0]);
        stir!(cells[5], cells[5], cells[7]);
        stir!(cells[6], cells[10], cells[2]);
        stir!(cells[7], cells[3], cells[9]);
        stir!(cells[8], cells[8], cells[4]);
        stir!(cells[9], cells[1], cells[11]);
        stir!(cells[10], cells[6], cells[6]);
        stir!(cells[11], cells[11], cells[1]);
        stir!(cells[0], cells[4], cells[8]);
        stir!(cells[1], cells[9], cells[3]);
        stir!(cells[2], cells[2], cells[10]);
        stir!(cells[3], cells[7], cells[5]);
        stir!(cells[4], cells[0], cells[0]);
        stir!(cells[5], cells[5], cells[7]);
        stir!(cells[6], cells[10], cells[2]);
        stir!(cells[7], cells[3], cells[9]);
        stir!(cells[8], cells[8], cells[4]);
        stir!(cells[9], cells[1], cells[11]);
        stir!(cells[10], cells[6], cells[6]);
        stir!(cells[11], cells[11], cells[1]);
        stir!(cells[0], cells[4], cells[8]);
        stir!(cells[1], cells[9], cells[3]);
        stir!(cells[2], cells[2], cells[10]);
        stir!(cells[3], cells[7], cells[5]);
        stir!(cells[4], cells[0], cells[0]);
        stir!(cells[5], cells[5], cells[7]);
        stir!(cells[6], cells[10], cells[2]);
        stir!(cells[7], cells[3], cells[9]);
        stir!(cells[8], cells[8], cells[4]);
        stir!(cells[9], cells[1], cells[11]);
        stir!(cells[10], cells[6], cells[6]);
        stir!(cells[11], cells[11], cells[1]);
    }
}

fn main() {
    let mut cells = [0u32; 12];
    for (i, cell) in cells.iter_mut().enumerate() {
        *cell = (i as u32 + 1) * 0x0101;
    }
    churn(&mut cells);
    for cell in cells {
        print!("{cell:08x} ");
    }
    println!();
}
