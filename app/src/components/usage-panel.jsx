// Usage, the subscription and top-ups: a page within the account, and also all
// of /account#top-up when that address is opened itself.
import React, { useCallback, useEffect, useRef, useState } from "react";
import styles from "../pages/auth-page.module.css";
import { ErrorNotice } from "./error-notice";
import { ConfirmRow, Line, Row } from "./rows";
import { SuccessNotice } from "./success-notice";
import {
  canSubscribe,
  date,
  dollars,
  getBilling,
  goToCheckout,
  goToPortal,
  newId,
  percent,
  topUp,
} from "../lib/billing";

/** The user's billing, `null` until it has loaded. */
export function useBilling() {
  const [billing, setBilling] = useState(null);
  const refresh = useCallback(() => getBilling().then(setBilling), []);
  return { billing, refresh };
}

// What a top-up came to.
const results = {
  paid: (amount) => ({
    success: {
      title: "Top-up successful",
      detail: `$${amount} was added to your balance.`,
    },
  }),
  declined: (amount, { message }) => ({
    error: { title: "Payment declined", detail: message },
  }),
  requires_action: (amount, { url }) => ({
    error: {
      title: "Your bank needs a word",
      detail: (
        <>
          <a href={url}>Confirm the payment</a> to add your ${amount}.
        </>
      ),
    },
  }),
  pending: () => ({
    status: "Payment is processing. Your balance updates once it clears.",
  }),
  failed: () => ({
    error: { title: "Payment failed", detail: "You were not charged." },
  }),
};

export const describeFailure = (failure) => ({
  error: { title: "Something went wrong", detail: failure.message },
});

const brandName = (brand) => brand.charAt(0).toUpperCase() + brand.slice(1);

// `message` is what to say: `{ success }`, `{ error }` or `{ status }`.
export const UsagePanel = ({
  billing,
  refresh,
  message,
  setMessage,
  // Where the billing portal comes back to.
  from = "usage",
}) => {
  const [busy, setBusy] = useState(false);
  // The amount chosen and waiting to be confirmed.
  const [chosen, setChosen] = useState(null);
  // Leaving the page lets go of it.
  useEffect(() => {
    const clear = () => setChosen(null);
    window.addEventListener("hashchange", clear);
    return () => window.removeEventListener("hashchange", clear);
  }, []);
  // A click whose answer never came is asked about again under the same id, so
  // that trying again can't charge twice.
  const unanswered = useRef({});

  const run = async (action) => {
    setMessage({});
    setBusy(true);
    try {
      await action();
    } catch (failure) {
      setMessage(describeFailure(failure));
    }
    setBusy(false);
  };

  // Stays busy while the browser leaves.
  const subscribe = () => run(() => goToCheckout());

  const buy = (amount) =>
    run(async () => {
      const id = (unanswered.current[amount] ??= newId());
      let result;
      try {
        result = await topUp(id, amount);
      } catch (failure) {
        // Refused outright, so the next click is a new one. With no answer, or
        // the server's own failure, the charge may have gone through.
        if (failure.status && failure.status !== 500) {
          delete unanswered.current[amount];
        }
        throw failure;
      }
      delete unanswered.current[amount];
      setChosen(null);
      // The new balance is in view by the time it is announced.
      await refresh().catch(() => {});
      setMessage(results[result.status](amount, result));
    });

  const subscription = billing?.subscription;
  const open = canSubscribe(subscription);

  const { success, error, status } = message;
  return (
    <>
      {success && (
        <SuccessNotice title={success.title}>{success.detail}</SuccessNotice>
      )}
      {error && <ErrorNotice title={error.title}>{error.detail}</ErrorNotice>}
      {billing && subscription && !subscription.active && !open && (
        <ErrorNotice title="Subscription payment overdue">
          Your last subscription payment didn’t go through. Update your card
          under Manage billing to carry on.
        </ErrorNotice>
      )}
      <p role="status" className={styles.status}>
        {status}
      </p>

      {billing && (
        <div className={styles.rows}>
          {subscription?.active && (
            <>
              <Line
                label="Subscription used"
                value={percent(billing.period_percent)}
              />
              <Line
                label={subscription.cancels ? "Ends" : "Resets"}
                value={date(subscription.renews_at)}
              />
            </>
          )}
          <Line
            label="Top-up balance"
            value={dollars(billing.topup_balance_micro_usd)}
          />
          {open && (
            <Row
              label="Subscribe for $5 a month"
              disabled={busy}
              onClick={subscribe}
            />
          )}
          {!open && (
            <Row
              label="Manage billing"
              disabled={busy}
              onClick={() => run(() => goToPortal(from))}
            />
          )}
          {billing.card && (
            <>
              <Line
                label="Card"
                value={`${brandName(billing.card.brand)} ending ${billing.card.last4}`}
              />
              {billing.topup_amounts.map((amount) => (
                <ConfirmRow
                  key={amount}
                  label={`Add $${amount}`}
                  armed={chosen === amount}
                  busy={busy}
                  // Choosing it again takes the choice back.
                  onChoose={() => {
                    setMessage({});
                    setChosen(chosen === amount ? null : amount);
                  }}
                  onConfirm={() => buy(amount)}
                />
              ))}
            </>
          )}
        </div>
      )}
      {billing?.card && (
        <p className={styles.fine}>Tax may be added. Top-ups don’t expire.</p>
      )}
    </>
  );
};
