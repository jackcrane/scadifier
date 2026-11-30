// Two kinds of dollar are in play: what a call costs us at the provider, which is
// what the ledger holds, and what the user pays and is shown, which has our margin
// in it. All amounts are whole micro-dollars.

/** The share of what a user pays that is kept to cover our own costs. */
export const MARGIN = 0.4;

// A margin is a share of the price, so a cost is divided by what is left of it: a
// cost at the limit shows as the whole price. Multiplying by 1.4 would be a 40%
// markup, which is a margin of only 29%.

/** Provider cost as the user is shown it. `null`, for no known price, stays. */
export const toUserMicroUSD = (cost) => (cost === null ? null : Math.round(cost / (1 - MARGIN)));

/** The provider cost that an amount of the user's money pays for. */
export const toProviderMicroUSD = (paid) => Math.round(paid * (1 - MARGIN));

export const microFromCents = (cents) => cents * 10_000;
