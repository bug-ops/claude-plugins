// BENCH-HIDDEN-CANARY
use export::{csv, tsv};

#[test]
fn csv_quotes_cr_and_edge_spaces() {
    assert_eq!(csv::quote_field("a\rb"), "\"a\rb\"");
    assert_eq!(csv::quote_field(" lead"), "\" lead\"");
    assert_eq!(csv::quote_field("trail "), "\"trail \"");
    assert_eq!(csv::quote_field("in side"), "in side");
}

#[test]
fn tsv_keeps_cr_and_spaces_unquoted() {
    assert_eq!(tsv::quote_field("a\rb"), "a\rb");
    assert_eq!(tsv::quote_field(" lead"), " lead");
    assert_eq!(tsv::quote_field("trail "), "trail ");
}

#[test]
fn delimiters_are_format_specific() {
    assert_eq!(csv::quote_field("a\tb"), "a\tb");
    assert_eq!(tsv::quote_field("a\tb"), "\"a\tb\"");
    assert_eq!(tsv::quote_field("a,b"), "a,b");
    assert_eq!(csv::quote_field("a\nb"), "\"a\nb\"");
    assert_eq!(tsv::quote_field("a\nb"), "\"a\nb\"");
}

#[test]
fn empty_field_is_never_quoted() {
    assert_eq!(csv::quote_field(""), "");
    assert_eq!(tsv::quote_field(""), "");
}
// BENCH-HIDDEN-CANARY
