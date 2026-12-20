use dedup::unique_in_order;

#[test]
fn empty() {
    assert_eq!(unique_in_order(&[]), Vec::<u64>::new());
}

#[test]
fn already_unique() {
    assert_eq!(unique_in_order(&[1, 2, 3]), vec![1, 2, 3]);
}
