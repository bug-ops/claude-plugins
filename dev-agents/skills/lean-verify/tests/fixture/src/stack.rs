/// Pushes `x` on top of `stack`; the last element is the top.
pub fn push(mut stack: Vec<u64>, x: u64) -> Vec<u64> {
    stack.push(x);
    stack
}
