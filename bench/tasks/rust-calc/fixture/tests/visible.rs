use calc::{evaluate, CalcError, Env};

fn eval(s: &str) -> f64 {
    evaluate(s, &Env::new()).unwrap()
}

#[test]
fn precedence() {
    assert_eq!(eval("2 + 3 * 4"), 14.0);
    assert_eq!(eval("(2 + 3) * 4"), 20.0);
}

#[test]
fn power_is_right_associative() {
    assert_eq!(eval("2 ^ 3 ^ 2"), 512.0);
}

#[test]
fn variables() {
    let mut env = Env::new();
    env.set("x", 4.0);
    assert_eq!(evaluate("x * x - 1", &env), Ok(15.0));
}

#[test]
fn errors() {
    assert_eq!(evaluate("1 / 0", &Env::new()), Err(CalcError::DivisionByZero));
    assert_eq!(evaluate("y", &Env::new()), Err(CalcError::UnknownVariable("y".into())));
    assert_eq!(evaluate("(1 + 2", &Env::new()), Err(CalcError::UnexpectedEnd));
}

#[test]
fn subtraction_chain() {
    assert_eq!(eval("10 - 4 - 3"), 3.0);
}
