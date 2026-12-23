// Traits you define yourself: impls on structs, enums and built-in types,
// default methods, supertraits, associated functions and constants, and
// trait objects (`dyn Trait`) in boxes, references, vectors and fields.

// ---------------------------------------------------------------- shapes

trait Shape {
    fn area(&self) -> f64;
    fn name(&self) -> String;
    fn scale(&mut self, factor: f64);

    fn describe(&self) -> String {
        format!("{} with area {:.2}", self.name(), self.area())
    }
    fn is_big(&self) -> bool {
        self.area() > 10.0
    }
}

struct Circle {
    radius: f64,
}

struct Rect {
    w: f64,
    h: f64,
}

struct Dot;

impl Shape for Circle {
    fn area(&self) -> f64 {
        3.14159 * self.radius * self.radius
    }
    fn name(&self) -> String {
        String::from("circle")
    }
    fn scale(&mut self, factor: f64) {
        self.radius *= factor;
    }
}

impl Shape for Rect {
    fn area(&self) -> f64 {
        self.w * self.h
    }
    fn name(&self) -> String {
        "rect".to_string()
    }
    fn scale(&mut self, factor: f64) {
        self.w *= factor;
        self.h *= factor;
    }
    // overrides the default
    fn describe(&self) -> String {
        format!("a {}x{} rectangle", self.w, self.h)
    }
}

impl Shape for Dot {
    fn area(&self) -> f64 {
        0.0
    }
    fn name(&self) -> String {
        "dot".into()
    }
    fn scale(&mut self, _factor: f64) {}
}

impl Rect {
    fn square(side: f64) -> Rect {
        Rect { w: side, h: side }
    }
    // an inherent method and a trait method may share a name: this one wins
    fn name(&self) -> String {
        "inherent rect".to_string()
    }
}

fn total_area(shapes: &[Box<dyn Shape>]) -> f64 {
    let mut total = 0.0;
    for s in shapes {
        total += s.area();
    }
    total
}

fn print_it(s: &dyn Shape) {
    println!("  {}", s.describe());
}

fn grow(s: &mut dyn Shape) {
    s.scale(2.0);
}

fn larger<'a>(a: &'a dyn Shape, b: &'a dyn Shape) -> &'a dyn Shape {
    if a.area() > b.area() {
        a
    } else {
        b
    }
}

fn make(kind: u8) -> Box<dyn Shape> {
    match kind {
        0 => Box::new(Circle { radius: 1.0 }),
        1 => Box::new(Rect::square(2.0)),
        _ => Box::new(Dot),
    }
}

fn show(s: &impl Shape) -> String {
    format!("<{}>", s.name())
}

fn big(s: impl Shape) -> bool {
    s.is_big()
}

fn unit_circle() -> impl Shape {
    Circle { radius: 1.0 }
}

fn shapes() {
    println!("shapes:");
    let mut c = Circle { radius: 2.0 };
    let mut r = Rect { w: 3.0, h: 4.0 };
    println!("  {}", c.describe());
    println!("  {}", r.describe());
    println!("  {} / {}", r.name(), Shape::name(&r));
    println!("  {} {}", c.is_big(), Dot.is_big());

    c.scale(0.5);
    grow(&mut r);
    print_it(&c);
    print_it(&r);
    print_it(&Dot);
    println!("  larger: {}", larger(&c, &r).name());

    let mut list: Vec<Box<dyn Shape>> = vec![Box::new(c), Box::new(r)];
    list.push(Box::new(Dot));
    list.push(make(0));
    list.push(make(1));
    println!("  total {:.3}", total_area(&list));
    for s in list.iter_mut() {
        s.scale(10.0);
    }
    let names: Vec<String> = list.iter().map(|s| s.name()).collect();
    println!("  {:?}", names);
    println!("  total {:.1}", total_area(&list));
    let biggest = list
        .iter()
        .fold(0.0, |best: f64, s| if s.area() > best { s.area() } else { best });
    println!("  biggest {:.1}", biggest);
    println!("  big ones: {}", list.iter().filter(|s| s.is_big()).count());

    println!("  {} {}", show(&Dot), show(&Rect::square(1.0)));
    println!("  {} {}", big(Rect::square(5.0)), big(Dot));
    let u = unit_circle();
    println!("  {}", u.describe());

    let boxed: Box<dyn Shape> = Box::new(Rect::square(3.0));
    print_it(&*boxed);
    print_it(boxed.as_ref());
    let maybe: Option<Box<dyn Shape>> = Some(make(2));
    if let Some(s) = &maybe {
        println!("  maybe {}", s.name());
    }
}

// ------------------------------------------- traits on built-in types, enums

trait Describe {
    fn describe(&self) -> String;
    fn shout(&self) -> String {
        self.describe().to_uppercase()
    }
}

#[derive(Debug, Clone, Copy, PartialEq)]
enum Light {
    Red,
    Green,
    Blinking(u8),
}

impl Describe for i32 {
    fn describe(&self) -> String {
        format!("the integer {}", self)
    }
}

impl Describe for bool {
    fn describe(&self) -> String {
        if *self { "yes".to_string() } else { "no".to_string() }
    }
}

impl Describe for String {
    fn describe(&self) -> String {
        format!("the string {:?}", self)
    }
}

impl Describe for str {
    fn describe(&self) -> String {
        format!("the str {:?}", self)
    }
}

impl Describe for Vec<i32> {
    fn describe(&self) -> String {
        format!("{} numbers", self.len())
    }
    fn shout(&self) -> String {
        format!("{} NUMBERS!", self.len())
    }
}

impl Describe for (i32, i32) {
    fn describe(&self) -> String {
        format!("the pair {} and {}", self.0, self.1)
    }
}

impl Describe for Option<i32> {
    fn describe(&self) -> String {
        match self {
            Some(n) => format!("maybe {}", n),
            None => "nothing".to_string(),
        }
    }
}

impl Describe for Light {
    fn describe(&self) -> String {
        match self {
            Light::Red => "stop".to_string(),
            Light::Green => "go".to_string(),
            Light::Blinking(n) => format!("blink {} times", n),
        }
    }
}

fn say(d: &dyn Describe) -> String {
    d.shout()
}

fn builtins() {
    println!("builtins:");
    println!("  {}", 42.describe());
    println!("  {}", true.describe());
    println!("  {}", "abc".describe());
    println!("  {}", String::from("owned").describe());
    println!("  {}", vec![1, 2, 3].describe());
    println!("  {}", (1, 2).describe());
    println!("  {}", Some(7).describe());
    println!("  {}", Light::Blinking(3).describe());
    println!("  {} {} {}", 7.shout(), vec![1].shout(), Light::Green.shout());
    let n = 5;
    println!("  {} {}", say(&n), say(&Light::Red));
    println!("  {} {}", say(&vec![4, 5]), say(&String::from("text")));

    let things: Vec<Box<dyn Describe>> = vec![
        Box::new(1),
        Box::new(false),
        Box::new(String::from("s")),
        Box::new(vec![9, 9]),
        Box::new((3, 4)),
        Box::new(None),
        Box::new(Light::Red),
        Box::new(Light::Blinking(2)),
    ];
    for t in &things {
        println!("  - {}", t.describe());
    }
    println!("  {}", things.iter().map(|t| t.shout()).collect::<Vec<_>>().join(" | "));
}

// ------------------------------- associated functions, constants, supertraits

trait Vehicle {
    const WHEELS: u32;
    const FUEL: &'static str = "diesel";

    fn parked(plate: &str) -> Self;
    fn plate(&self) -> String;
    fn range(&self) -> u32;

    fn summary(&self) -> String {
        format!("{}: {} km on {}", self.plate(), self.range(), Self::FUEL)
    }
    fn axles(&self) -> u32 {
        Self::WHEELS / 2
    }
}

struct Lorry {
    plate: String,
}

struct Scooter {
    plate: String,
    charge: u32,
}

impl Vehicle for Lorry {
    const WHEELS: u32 = 6;

    fn parked(plate: &str) -> Self {
        Lorry { plate: plate.to_string() }
    }
    fn plate(&self) -> String {
        self.plate.clone()
    }
    fn range(&self) -> u32 {
        900
    }
}

impl Vehicle for Scooter {
    const WHEELS: u32 = 2;
    const FUEL: &'static str = "electricity";

    fn parked(plate: &str) -> Scooter {
        Scooter { plate: plate.to_string(), charge: 80 }
    }
    fn plate(&self) -> String {
        format!("scooter {}", self.plate)
    }
    fn range(&self) -> u32 {
        self.charge / 2
    }
    fn summary(&self) -> String {
        format!("{} ({}% charged, {} km of {})", self.plate, self.charge, self.range(), Self::FUEL)
    }
}

trait Named {
    fn name(&self) -> String;
}

trait Greeter: Named {
    fn greet(&self) -> String {
        format!("Hello, {}!", self.name())
    }
}

trait Polite: Greeter {
    fn farewell(&self) -> String {
        format!("{} Goodbye, {}.", self.greet(), self.name())
    }
}

struct Person {
    name: String,
}

struct Robot {
    id: u32,
}

impl Named for Person {
    fn name(&self) -> String {
        self.name.clone()
    }
}
impl Greeter for Person {}
impl Polite for Person {}

impl Named for Robot {
    fn name(&self) -> String {
        format!("unit {}", self.id)
    }
}
impl Greeter for Robot {
    fn greet(&self) -> String {
        format!("GREETINGS FROM {}", self.name().to_uppercase())
    }
}
impl Polite for Robot {}

fn send_off(p: &dyn Polite) -> String {
    format!("{} / {}", p.name(), p.farewell())
}

fn vehicles() {
    println!("vehicles:");
    let l: Lorry = Vehicle::parked("LRY 1");
    let s = Scooter::parked("S-22");
    let spare = <Lorry as Vehicle>::parked("LRY 2");
    println!("  {}", l.summary());
    println!("  {}", s.summary());
    println!("  {} has {} axles, {} has {}", spare.plate(), spare.axles(), s.plate(), s.axles());
    println!("  {} {} {}", Lorry::WHEELS, <Scooter as Vehicle>::WHEELS, Lorry::WHEELS + Scooter::WHEELS);
    println!("  {} {}", Lorry::FUEL, Scooter::FUEL);
    println!("  {}", Vehicle::range(&l));
    println!("  {}", <Scooter as Vehicle>::summary(&s));

    let p = Person { name: "Ada".to_string() };
    let r = Robot { id: 7 };
    println!("  {}", p.greet());
    println!("  {}", r.greet());
    println!("  {}", send_off(&p));
    println!("  {}", send_off(&r));
    let crowd: Vec<&dyn Greeter> = vec![&p, &r];
    for g in crowd {
        println!("  {} -> {}", g.name(), g.greet());
    }
}

// --------------------------------------- two traits with the same method name

// a sailor's knots are a speed, a scout's are tied in rope
trait Sailor {
    fn knots(&self) -> String;
}

trait Scout {
    fn knots(&self) -> String;
}

struct Camper;

impl Sailor for Camper {
    fn knots(&self) -> String {
        "twelve, with the wind behind".to_string()
    }
}

impl Scout for Camper {
    fn knots(&self) -> String {
        "a bowline and two half hitches".to_string()
    }
}

// and the type's own method is the one a plain call finds
impl Camper {
    fn knots(&self) -> String {
        "in the tent ropes, again".to_string()
    }
}

// ------------------------------------------------ state behind trait objects

trait Counter {
    fn tick(&mut self);
    fn value(&self) -> i64;
    fn reset(&mut self);
}

struct Up {
    n: i64,
}

struct Doubling {
    n: i64,
}

#[derive(Debug, PartialEq, Clone, Copy)]
enum Switch {
    Off,
    On,
}

impl Counter for Up {
    fn tick(&mut self) {
        self.n += 1;
    }
    fn value(&self) -> i64 {
        self.n
    }
    fn reset(&mut self) {
        self.n = 0;
    }
}

impl Counter for Doubling {
    fn tick(&mut self) {
        self.n *= 2;
    }
    fn value(&self) -> i64 {
        self.n
    }
    fn reset(&mut self) {
        self.n = 1;
    }
}

// an enum, and an integer, can keep state too
impl Counter for Switch {
    fn tick(&mut self) {
        *self = match *self {
            Switch::Off => Switch::On,
            Switch::On => Switch::Off,
        };
    }
    fn value(&self) -> i64 {
        if *self == Switch::On { 1 } else { 0 }
    }
    fn reset(&mut self) {
        *self = Switch::Off;
    }
}

impl Counter for i64 {
    fn tick(&mut self) {
        *self -= 1;
    }
    fn value(&self) -> i64 {
        *self
    }
    fn reset(&mut self) {
        *self = 100;
    }
}

struct Panel {
    main: Box<dyn Counter>,
    spares: Vec<Box<dyn Counter>>,
}

impl Panel {
    fn tick_all(&mut self) {
        self.main.tick();
        for c in self.spares.iter_mut() {
            c.tick();
        }
    }
    fn readout(&self) -> Vec<i64> {
        let mut out = vec![self.main.value()];
        for c in &self.spares {
            out.push(c.value());
        }
        out
    }
}

fn tick_twice(c: &mut dyn Counter) {
    c.tick();
    c.tick();
}

fn run(c: &mut impl Counter, times: u32) -> i64 {
    for _ in 0..times {
        c.tick();
    }
    c.value()
}

fn counters() {
    println!("counters:");
    let mut up = Up { n: 0 };
    let mut sw = Switch::Off;
    let mut n: i64 = 10;
    tick_twice(&mut up);
    tick_twice(&mut sw);
    tick_twice(&mut n);
    sw.tick();
    n.tick();
    println!("  {} {:?} {}", up.value(), sw, n);
    println!("  {} {} {}", run(&mut up, 3), run(&mut sw, 3), run(&mut n, 3));
    println!("  {} {:?} {}", up.n, sw, n);

    let mut panel = Panel {
        main: Box::new(Doubling { n: 1 }),
        spares: vec![Box::new(Up { n: 5 }), Box::new(Switch::On), Box::new(40i64)],
    };
    panel.tick_all();
    panel.tick_all();
    panel.tick_all();
    println!("  {:?}", panel.readout());
    panel.main = Box::new(Up { n: -1 });
    panel.spares[0].reset();
    panel.spares[2].reset();
    panel.tick_all();
    println!("  {:?}", panel.readout());
    let total: i64 = panel.spares.iter().map(|c| c.value()).sum();
    println!("  {}", total);
}

// ---------------------------------------------------------------------
// In a default method, `self.label()` is the trait's `label`, even for a
// type that has a method of its own by that name.

trait Labelled {
    fn label(&self) -> String;
    fn loud(&self) -> String {
        self.label().to_uppercase()
    }
    fn twice(&self) -> String {
        format!("{0} {0}", Self::label(self))
    }
}

struct Tin;

impl Tin {
    fn label(&self) -> String {
        String::from("a tin of my own")
    }
}

impl Labelled for Tin {
    fn label(&self) -> String {
        String::from("tin")
    }
}

enum Jar {
    Empty,
    Full(u32),
}

impl Jar {
    fn label(&self) -> String {
        String::from("a jar of my own")
    }
}

impl Labelled for Jar {
    fn label(&self) -> String {
        match self {
            Jar::Empty => String::from("empty jar"),
            Jar::Full(n) => format!("jar of {}", n),
        }
    }
}

fn labels() {
    println!("labels:");
    println!("  {} / {} / {}", Tin.label(), Tin.loud(), Labelled::label(&Tin));
    println!("  {} / {}", Tin.twice(), <Tin as Labelled>::loud(&Tin));
    let jar = Jar::Full(3);
    println!("  {} / {} / {}", jar.label(), jar.loud(), Labelled::label(&jar));
    println!("  {} / {}", Jar::Empty.twice(), jar.twice());
    let all: Vec<Box<dyn Labelled>> = vec![Box::new(Tin), Box::new(Jar::Empty), Box::new(jar)];
    for l in all.iter() {
        println!("  {} -> {}", l.label(), l.loud());
    }
}

fn main() {
    shapes();
    builtins();
    vehicles();

    println!("ambiguity:");
    let camper = Camper;
    println!("  {}", camper.knots());
    println!("  {}", Sailor::knots(&camper));
    println!("  {}", Scout::knots(&camper));
    println!("  {}", <Camper as Scout>::knots(&camper));

    counters();
    labels();
}
