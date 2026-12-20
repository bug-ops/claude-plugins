// BENCH-HIDDEN-CANARY
use dedup::unique_in_order;
use std::time::{Duration, Instant};

#[test]
fn keeps_first_occurrence_order() {
    assert_eq!(unique_in_order(&[3, 1, 3, 2, 1]), vec![3, 1, 2]);
}

#[test]
fn all_duplicates() {
    assert_eq!(unique_in_order(&[7, 7, 7]), vec![7]);
}

#[test]
fn large_input_is_fast_and_ordered() {
    let items: Vec<u64> = (0..200_000u64).map(|i| (i * 7_919) % 100_003).collect();
    let start = Instant::now();
    let out = unique_in_order(&items);
    assert!(start.elapsed() < Duration::from_secs(3), "took {:?}", start.elapsed());
    assert_eq!(out.len(), 100_003);
    assert_eq!(&out[..3], &[0, 7_919, 15_838]);
}
// BENCH-HIDDEN-CANARY
