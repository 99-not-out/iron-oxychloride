// Bodies that pull on one another: f64 arithmetic over a Vec of structs.

const STEPS: u32 = 5_000_000;

#[derive(Clone, Copy)]
struct Body {
    x: f64,
    y: f64,
    z: f64,
    vx: f64,
    vy: f64,
    vz: f64,
    mass: f64,
}

fn body(x: f64, y: f64, z: f64, vx: f64, vy: f64, vz: f64, mass: f64) -> Body {
    Body { x, y, z, vx, vy, vz, mass }
}

fn energy(bodies: &[Body]) -> f64 {
    let mut total = 0.0;
    for i in 0..bodies.len() {
        let a = bodies[i];
        total += 0.5 * a.mass * (a.vx * a.vx + a.vy * a.vy + a.vz * a.vz);
        for j in (i + 1)..bodies.len() {
            let b = bodies[j];
            let dx = a.x - b.x;
            let dy = a.y - b.y;
            let dz = a.z - b.z;
            total -= a.mass * b.mass / (dx * dx + dy * dy + dz * dz).sqrt();
        }
    }
    total
}

fn advance(bodies: &mut Vec<Body>, dt: f64) {
    let count = bodies.len();
    for i in 0..count {
        for j in (i + 1)..count {
            let dx = bodies[i].x - bodies[j].x;
            let dy = bodies[i].y - bodies[j].y;
            let dz = bodies[i].z - bodies[j].z;
            let apart = dx * dx + dy * dy + dz * dz;
            let pull = dt / (apart * apart.sqrt());
            let mi = bodies[i].mass;
            let mj = bodies[j].mass;
            bodies[i].vx -= dx * mj * pull;
            bodies[i].vy -= dy * mj * pull;
            bodies[i].vz -= dz * mj * pull;
            bodies[j].vx += dx * mi * pull;
            bodies[j].vy += dy * mi * pull;
            bodies[j].vz += dz * mi * pull;
        }
    }
    for b in bodies.iter_mut() {
        b.x += dt * b.vx;
        b.y += dt * b.vy;
        b.z += dt * b.vz;
    }
}

fn main() {
    let mut bodies = vec![
        body(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 40.0),
        body(3.5, 0.0, 0.2, 0.0, 3.3, 0.0, 0.03),
        body(-6.0, 1.0, -0.3, -0.4, -2.5, 0.05, 0.011),
        body(0.5, 9.5, 0.0, -2.0, 0.1, 0.0, 0.002),
        body(-1.0, -14.0, 0.6, 1.65, -0.1, 0.02, 0.0045),
        body(18.0, 5.0, -1.0, -0.35, 1.4, 0.0, 0.0007),
    ];
    println!("{:.9}", energy(&bodies));
    for _ in 0..STEPS {
        advance(&mut bodies, 0.001);
    }
    println!("{:.9}", energy(&bodies));
}
