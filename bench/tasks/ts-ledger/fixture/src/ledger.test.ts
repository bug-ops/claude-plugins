import assert from "node:assert/strict";
import { test } from "node:test";
import { Ledger, InsufficientFunds, formatMoney, parseMoney, statement } from "./index.ts";

function ledger(): Ledger {
  const l = new Ledger();
  l.accounts.open("a", "Alice");
  l.accounts.open("b", "Bob", -5000);
  return l;
}

test("deposits and withdrawals move the balance", () => {
  const l = ledger();
  l.deposit("a", 10000, "salary");
  l.withdraw("a", 2550);
  assert.equal(l.balance("a"), 7450);
});

test("withdrawal beyond the overdraft limit is refused", () => {
  const l = ledger();
  assert.throws(() => l.withdraw("a", 1), InsufficientFunds);
  l.withdraw("b", 5000);
  assert.throws(() => l.withdraw("b", 1), InsufficientFunds);
});

test("money formatting round-trips", () => {
  assert.equal(formatMoney(-1234), "-12.34");
  assert.equal(parseMoney("0.5"), 50);
  assert.equal(formatMoney(parseMoney("19.99")), "19.99");
});

test("statement lists entries with a running balance", () => {
  const l = ledger();
  l.deposit("a", 10000, "salary");
  l.withdraw("a", 2550, "rent");
  assert.equal(
    statement(l, "a"),
    ["Statement for Alice (a)", "#1  Deposit: salary  100.00  100.00", "#2  Withdrawal: rent  -25.50  74.50", "Balance: 74.50"].join("\n"),
  );
});
