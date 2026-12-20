import type { Ledger, Entry } from "./ledger.ts";
import { formatMoney } from "./money.ts";

/** Text of one entry on a statement. */
export function describe(entry: Entry): string {
  switch (entry.kind) {
    case "deposit":
      return entry.memo ? `Deposit: ${entry.memo}` : "Deposit";
    case "withdrawal":
      return entry.memo ? `Withdrawal: ${entry.memo}` : "Withdrawal";
  }
}

/**
 * Statement of one account: a title line, then `#seq  description  amount  balance` per entry,
 * columns separated by two spaces, and a closing `Balance: x` line.
 */
export function statement(ledger: Ledger, account: string): string {
  const acc = ledger.accounts.get(account);
  const lines = [`Statement for ${acc.name} (${acc.id})`];
  let running = 0;
  for (const entry of ledger.history(account)) {
    running += entry.amount;
    lines.push(`#${entry.seq}  ${describe(entry)}  ${formatMoney(entry.amount)}  ${formatMoney(running)}`);
  }
  lines.push(`Balance: ${formatMoney(running)}`);
  return lines.join("\n");
}
