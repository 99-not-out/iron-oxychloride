// Escape times over a grid of the complex plane: f64 arithmetic in local
// variables, and nothing else.

const WIDTH: usize = 1500;
const HEIGHT: usize = 1000;
const LIMIT: u32 = 400;

fn escape_time(cr: f64, ci: f64) -> u32 {
    let mut zr = 0.0;
    let mut zi = 0.0;
    let mut steps = 0;
    while steps < LIMIT {
        let zr2 = zr * zr;
        let zi2 = zi * zi;
        if zr2 + zi2 > 4.0 {
            break;
        }
        zi = 2.0 * zr * zi + ci;
        zr = zr2 - zi2 + cr;
        steps += 1;
    }
    steps
}

fn main() {
    let mut held = 0u32;
    let mut total: u64 = 0;
    for row in 0..HEIGHT {
        let ci = -1.2 + 2.4 * (row as f64) / (HEIGHT as f64);
        for col in 0..WIDTH {
            let cr = -2.2 + 3.2 * (col as f64) / (WIDTH as f64);
            let steps = escape_time(cr, ci);
            if steps == LIMIT {
                held += 1;
            }
            total += steps as u64;
        }
    }
    println!("{} points never left, {} steps in all", held, total);
}
