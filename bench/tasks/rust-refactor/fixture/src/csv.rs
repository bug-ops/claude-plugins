//! RFC 4180-style CSV.

use crate::record::Table;

/// Renders the header and every record as CSV lines.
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
            out.push(',');
        }
        out.push_str(&quote_field(field));
    }
    out.push('\n');
    out
}

/// Quotes a field when it contains the delimiter, a quote, CR or LF, or has leading or trailing
/// spaces (spreadsheets trim unquoted spaces); quotes inside are doubled.
pub fn quote_field(field: &str) -> String {
    let needs_quotes = field.contains(',')
        || field.contains('"')
        || field.contains('\n')
        || field.contains('\r')
        || field.starts_with(' ')
        || field.ends_with(' ');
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
