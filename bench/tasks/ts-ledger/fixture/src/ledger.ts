import { Accounts, AccountError } from "./accounts.ts";
import { type Cents, assertPositive } from "./money.ts";

export type EntryKind = "deposit" | "withdrawal";

export interface Entry {
  readonly seq: number;
  readonly account: string;
  readonly kind: EntryKind;
  /** Signed: positive credits the account, negative debits it. */
  readonly amount: Cents;
  readonly memo: string;
}

export class InsufficientFunds extends Error {}

/** Append-only journal of entries over a set of accounts. */
export class Ledger {
  readonly accounts = new Accounts();
  private readonly entries: Entry[] = [];

  balance(account: string): Cents {
    this.accounts.get(account);
    let total = 0;
    for (const e of this.entries) {
      if (e.account === account) total += e.amount;
    }
    return total;
  }

  history(account?: string): Entry[] {
    return this.entries.filter((e) => account === undefined || e.account === account);
  }

  deposit(account: string, amount: Cents, memo = ""): Entry {
    assertPositive(amount);
    this.accounts.get(account);
    return this.append(account, "deposit", amount, memo);
  }

  withdraw(account: string, amount: Cents, memo = ""): Entry {
    assertPositive(amount);
    this.checkFunds(account, amount);
    return this.append(account, "withdrawal", -amount, memo);
  }

  /** Throws InsufficientFunds when taking `amount` would push `account` below its overdraft limit. */
  protected checkFunds(account: string, amount: Cents): void {
    const acc = this.accounts.get(account);
    if (this.balance(account) - amount < acc.overdraftLimit) {
      throw new InsufficientFunds(`account ${account} cannot cover ${amount}`);
    }
  }

  protected append(account: string, kind: EntryKind, amount: Cents, memo: string): Entry {
    if (!this.accounts.has(account)) {
      throw new AccountError(`no account ${account}`);
    }
    const entry = { seq: this.entries.length + 1, account, kind, amount, memo };
    this.entries.push(entry);
    return entry;
  }
}
