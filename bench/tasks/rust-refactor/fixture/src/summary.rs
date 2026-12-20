//! Column summaries printed under an export.

use crate::record::Table;

/// Count, sum, min, and max of the numeric values of one column; non-numeric cells are skipped.
#[derive(Debug, Clone, PartialEq)]
pub struct Summary {
    pub count: usize,
    pub sum: f64,
    pub min: Option<f64>,
    pub max: Option<f64>,
}

/// Summarizes column `name`, or returns `None` when the table has no such column.
pub fn summarize(table: &Table, name: &str) -> Option<Summary> {
    let col = table.column(name)?;
    let mut s = Summary { count: 0, sum: 0.0, min: None, max: None };
    for record in &table.records {
        if let Ok(v) = record.fields[col].trim().parse::<f64>() {
            s.count += 1;
            s.sum += v;
            s.min = Some(s.min.map_or(v, |m| m.min(v)));
            s.max = Some(s.max.map_or(v, |m| m.max(v)));
        }
    }
    Some(s)
}

/// One line: `name: n=<count> sum=<sum> min=<min> max=<max>`, with `-` for a missing min or max.
pub fn render(name: &str, s: &Summary) -> String {
    let fmt = |v: Option<f64>| v.map_or_else(|| "-".to_string(), |v| format!("{v}"));
    format!("{name}: n={} sum={} min={} max={}", s.count, s.sum, fmt(s.min), fmt(s.max))
}
