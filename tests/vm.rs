// A tiny stack machine: enums, match, Vec as a stack, Result errors.
#[derive(Debug, Clone, Copy, PartialEq)]
enum Op {
    Push(i64),
    Add,
    Sub,
    Mul,
    Div,
    Dup,
    Swap,
    Jz(usize),
    Jmp(usize),
    Print,
    Halt,
}

#[derive(Debug)]
enum VmError {
    StackUnderflow(usize),
    DivideByZero { at: usize },
    BadJump(usize),
}

struct Vm {
    stack: Vec<i64>,
    pc: usize,
    steps: u32,
    output: Vec<i64>,
}

impl Vm {
    fn new() -> Vm {
        Vm { stack: Vec::new(), pc: 0, steps: 0, output: Vec::new() }
    }

    fn pop(&mut self) -> Result<i64, VmError> {
        match self.stack.pop() {
            Some(v) => Ok(v),
            None => Err(VmError::StackUnderflow(self.pc)),
        }
    }

    fn run(&mut self, program: &[Op]) -> Result<(), VmError> {
        while self.pc < program.len() {
            let op = program[self.pc];
            self.steps += 1;
            self.pc += 1;
            match op {
                Op::Push(v) => self.stack.push(v),
                Op::Add => {
                    let b = self.pop()?;
                    let a = self.pop()?;
                    self.stack.push(a + b);
                }
                Op::Sub => {
                    let b = self.pop()?;
                    let a = self.pop()?;
                    self.stack.push(a - b);
                }
                Op::Mul => {
                    let b = self.pop()?;
                    let a = self.pop()?;
                    self.stack.push(a * b);
                }
                Op::Div => {
                    let b = self.pop()?;
                    let a = self.pop()?;
                    if b == 0 {
                        return Err(VmError::DivideByZero { at: self.pc - 1 });
                    }
                    self.stack.push(a / b);
                }
                Op::Dup => {
                    let a = self.pop()?;
                    self.stack.push(a);
                    self.stack.push(a);
                }
                Op::Swap => {
                    let b = self.pop()?;
                    let a = self.pop()?;
                    self.stack.push(b);
                    self.stack.push(a);
                }
                Op::Jz(target) => {
                    if self.pop()? == 0 {
                        if target > program.len() {
                            return Err(VmError::BadJump(target));
                        }
                        self.pc = target;
                    }
                }
                Op::Jmp(target) => {
                    if target > program.len() {
                        return Err(VmError::BadJump(target));
                    }
                    self.pc = target;
                }
                Op::Print => {
                    let v = self.pop()?;
                    self.output.push(v);
                }
                Op::Halt => break,
            }
        }
        Ok(())
    }
}

fn countdown(from: i64) -> Vec<Op> {
    vec![
        Op::Push(from),
        Op::Dup,       // 1
        Op::Print,
        Op::Push(1),
        Op::Sub,
        Op::Dup,
        Op::Jz(8),
        Op::Jmp(1),
        Op::Halt,
    ]
}

fn main() {
    let mut vm = Vm::new();
    let result = vm.run(&countdown(5));
    println!("{:?} after {} steps, output {:?}, stack {:?}", result, vm.steps, vm.output, vm.stack);

    let programs: Vec<Vec<Op>> = vec![
        vec![Op::Push(6), Op::Push(7), Op::Mul, Op::Print],
        vec![Op::Push(1), Op::Add],
        vec![Op::Push(1), Op::Push(0), Op::Div],
        vec![Op::Jmp(99)],
        vec![Op::Push(2), Op::Push(3), Op::Swap, Op::Sub, Op::Print, Op::Halt, Op::Print],
    ];
    for (i, program) in programs.iter().enumerate() {
        let mut vm = Vm::new();
        match vm.run(program) {
            Ok(()) => println!("program {}: ok, output {:?}", i, vm.output),
            Err(VmError::StackUnderflow(pc)) => println!("program {}: stack underflow at {}", i, pc),
            Err(e) => println!("program {}: {:?}", i, e),
        }
    }
    println!("{}", programs[0][0] == Op::Push(6));
    println!("{:?}", programs[4].iter().filter(|op| **op == Op::Print).count());
}
