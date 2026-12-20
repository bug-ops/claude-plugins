//! Tab-separated values, as the reporting pipeline downstream reads them.

use crate::record::Table;

/// Renders the header and every record as TSV lines.
pub fn render(table: &Table) -> String {
    let mut out = String::new();
    out.push_str(&line(&table.header));
    for record in &table.records {
        out.push_str(&line(&record.fields));
    }
    out
}

fn line(fields: &[String]) -> String {
    let mut out = String::new();
    for (i, field) in fields.iter().enumerate() {
        if i > 0 {
            out.push('\t');
        }
        out.push_str(&quote_field(field));
    }
    out.push('\n');
    out
}

/// Quotes a field when it contains the delimiter, a quote, or LF; quotes inside are doubled.
/// The downstream reader keeps spaces and treats CR as data, so neither forces quotes here.
pub fn quote_field(field: &str) -> String {
    let needs_quotes = field.contains('\t') || field.contains('"') || field.contains('\n');
    if !needs_quotes {
        return field.to_string();
    }
    let mut out = String::with_capacity(field.len() + 2);
    out.push('"');
    for c in field.chars() {
        if c == '"' {
            out.push('"');
        }
        out.push(c);
    }
    out.push('"');
    out
}
