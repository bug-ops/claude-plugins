//! Exports tabular records as CSV or TSV.

pub mod csv;
pub mod record;
pub mod summary;
pub mod tsv;

pub use record::{Record, Table};

/// Output format of [`export`].
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Format {
    Csv,
    Tsv,
}

/// Renders `table` (header line first) in `format`, one line per record, `\n` line endings.
pub fn export(table: &Table, format: Format) -> String {
    match format {
        Format::Csv => csv::render(table),
        Format::Tsv => tsv::render(table),
    }
}
