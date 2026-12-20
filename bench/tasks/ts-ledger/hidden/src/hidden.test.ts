// BENCH-HIDDEN-CANARY
import assert from "node:assert/strict";
import { test } from "node:test";
import * as mod from "./index.ts";

const { Ledger, InsufficientFunds, formatMoney, statement } = mod;

function ledger() {
  const l = new Ledger();
  l.accounts.open("a", "Alice");
  l.accounts.open("b", "Bob", -5000);
  return l;
}

test("transfer moves money between accounts", () => {
  const l = ledger();
  l.deposit("a", 10000);
  assert.equal(l.transfer("a", "b", 2500, "lunch"), undefined);
  assert.equal(l.balance("a"), 7500);
  assert.equal(l.balance("b"), 2500);
});

test("transfer respects the overdraft limit and leaves no entries when refused", () => {
  const l = ledger();
  assert.throws(() => l.transfer("a", "b", 1), InsufficientFunds);
  l.transfer("b", "a", 5000);
  assert.equal(l.balance("b"), -5000);
  assert.throws(() => l.transfer("b", "a", 1), InsufficientFunds);
  assert.equal(l.history().length, 2);
});

test("a failed transfer changes nothing", () => {
  const l = ledger();
  l.deposit("a", 1000);
  assert.throws(() => l.transfer("a", "nobody", 500));
  assert.throws(() => l.transfer("a", "a", 500));
  assert.throws(() => l.transfer("a", "b", 0));
  assert.equal(l.balance("a"), 1000);
  assert.equal(l.history().length, 1);
});

test("statements name the other account", () => {
  const l = ledger();
  l.deposit("a", 10000, "salary");
  l.transfer("a", "b", 2550, "rent");
  l.transfer("b", "a", 50);
  assert.equal(
    statement(l, "a"),
    ["Statement for Alice (a)", "#1  Deposit: salary  100.00  100.00", "#2  Transfer to Bob: rent  -25.50  74.50",
      "#5  Transfer from Bob  0.50  75.00", "Balance: 75.00"].join("\n"),
  );
  assert.equal(
    statement(l, "b"),
    ["Statement for Bob (b)", "#3  Transfer from Alice: rent  25.50  25.50", "#4  Transfer to Alice  -0.50  25.00", "Balance: 25.00"].join("\n"),
  );
});

test("existing behaviour and the public API are unchanged", () => {
  assert.equal(formatMoney(123456789), "1234567.89");
  assert.deepEqual(Object.keys(mod).sort(), ["AccountError", "Accounts", "InsufficientFunds", "Ledger", "MoneyError", "formatMoney", "parseMoney", "statement"]);
});
// BENCH-HIDDEN-CANARY
