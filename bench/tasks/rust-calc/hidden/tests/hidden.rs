// BENCH-HIDDEN-CANARY
use calc::{evaluate, Env};

fn eval(s: &str) -> f64 {
    evaluate(s, &Env::new()).unwrap()
}

#[test]
fn subtraction_is_left_associative() {
    assert_eq!(eval("10 - 4 - 3"), 3.0);
    assert_eq!(eval("20 - 5 - 4 - 1"), 10.0);
}

#[test]
fn mixed_additive_chain() {
    assert_eq!(eval("2 - 3 + 4"), 3.0);
}

#[test]
fn division_is_left_associative() {
    assert_eq!(eval("100 / 10 / 2"), 5.0);
    assert_eq!(eval("8 / 2 * 4"), 16.0);
}

#[test]
fn power_stays_right_associative() {
    assert_eq!(eval("2 ^ 3 ^ 2"), 512.0);
    assert_eq!(eval("-2 ^ 2"), 4.0);
}
// BENCH-HIDDEN-CANARY
