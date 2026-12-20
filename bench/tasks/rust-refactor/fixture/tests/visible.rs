use export::{export, summary, Format, Record, Table};

fn table() -> Table {
    let mut t = Table::new(["name", "qty"]);
    t.push(Record::new(["apple", "3"]));
    t.push(Record::new(["pear, green", "5"]));
    t
}

#[test]
fn csv_quotes_commas() {
    assert_eq!(export(&table(), Format::Csv), "name,qty\napple,3\n\"pear, green\",5\n");
}

#[test]
fn tsv_leaves_commas() {
    assert_eq!(export(&table(), Format::Tsv), "name\tqty\napple\t3\npear, green\t5\n");
}

#[test]
fn quotes_are_doubled() {
    assert_eq!(export::csv::quote_field("say \"hi\""), "\"say \"\"hi\"\"\"");
    assert_eq!(export::tsv::quote_field("say \"hi\""), "\"say \"\"hi\"\"\"");
}

#[test]
fn summary_of_qty() {
    let s = summary::summarize(&table(), "qty").unwrap();
    assert_eq!(summary::render("qty", &s), "qty: n=2 sum=8 min=3 max=5");
}
