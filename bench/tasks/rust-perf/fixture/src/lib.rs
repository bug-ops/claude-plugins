/// Returns the distinct values of `items`, each once, in the order of their first occurrence.
pub fn unique_in_order(items: &[u64]) -> Vec<u64> {
    let mut out = Vec::new();
    for &item in items {
        if !out.contains(&item) {
            out.push(item);
        }
    }
    out
}
