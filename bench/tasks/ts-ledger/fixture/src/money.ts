// Amounts are integer cents everywhere; only formatMoney turns them into text.

export type Cents = number;

export class MoneyError extends Error {}

/** Throws unless `amount` is a whole number of cents. */
export function assertCents(amount: Cents): void {
  if (!Number.isInteger(amount)) {
    throw new MoneyError(`amount must be whole cents, got ${amount}`);
  }
}

/** Throws unless `amount` is a positive whole number of cents. */
export function assertPositive(amount: Cents): void {
  assertCents(amount);
  if (amount <= 0) {
    throw new MoneyError(`amount must be positive, got ${amount}`);
  }
}

// TODO: thousands separators for large amounts.
/** `-1234` → `"-12.34"`, `5` → `"0.05"`. */
export function formatMoney(amount: Cents): string {
  assertCents(amount);
  const sign = amount < 0 ? "-" : "";
  const abs = Math.abs(amount);
  const whole = Math.floor(abs / 100);
  const frac = String(abs % 100).padStart(2, "0");
  return `${sign}${whole}.${frac}`;
}

/** `"12.34"` → `1234`; accepts an optional sign and at most two decimals. */
export function parseMoney(text: string): Cents {
  const m = /^(-)?(\d+)(?:\.(\d{1,2}))?$/.exec(text.trim());
  if (!m) {
    throw new MoneyError(`not an amount: ${text}`);
  }
  const cents = Number(m[2]) * 100 + Number((m[3] ?? "0").padEnd(2, "0"));
  return m[1] ? -cents : cents;
}
