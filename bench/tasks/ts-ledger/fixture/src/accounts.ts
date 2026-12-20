import { type Cents, assertCents } from "./money.ts";

export interface Account {
  readonly id: string;
  readonly name: string;
  /** Lowest balance the account may reach; 0 means no overdraft. Never positive. */
  readonly overdraftLimit: Cents;
}

export class AccountError extends Error {}

/** Registry of accounts by id. */
export class Accounts {
  private readonly byId = new Map<string, Account>();

  open(id: string, name: string, overdraftLimit: Cents = 0): Account {
    if (this.byId.has(id)) {
      throw new AccountError(`account ${id} already exists`);
    }
    assertCents(overdraftLimit);
    if (overdraftLimit > 0) {
      throw new AccountError("overdraft limit must be zero or negative");
    }
    const account = { id, name, overdraftLimit };
    this.byId.set(id, account);
    return account;
  }

  get(id: string): Account {
    const account = this.byId.get(id);
    if (!account) {
      throw new AccountError(`no account ${id}`);
    }
    return account;
  }

  has(id: string): boolean {
    return this.byId.has(id);
  }

  list(): Account[] {
    return [...this.byId.values()];
  }
}
