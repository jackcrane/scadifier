import React, { useEffect, useState } from "react";
import styles from "./auth-page.module.css";
import { ErrorNotice } from "../components/error-notice";
import { SplitPage } from "../components/split-page";
import { getUser } from "../lib/auth";
import { canSubscribe, getBilling, goToCheckout } from "../lib/billing";

// Between making an account and seeing it: the offer of a subscription.
export const WelcomePage = () => {
  const [error, setError] = useState(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    const check = async () => {
      if (!(await getUser())) return window.location.replace("/register");
      const { subscription } = await getBilling();
      if (!canSubscribe(subscription)) window.location.replace("/account");
    };
    // The offer stands if this can't be found out.
    check().catch(() => {});
  }, []);

  const subscribe = async () => {
    setError(null);
    setBusy(true);
    try {
      await goToCheckout("welcome");
    } catch (failure) {
      setError(failure.message);
      setBusy(false);
    }
  };

  return (
    <SplitPage image="/screenshot-for-auth.png">
      <h1 className={styles.title}>Want to unlock more?</h1>
      <p className={styles.lede}>
        Your account is ready. Subscribing unlocks AI tools and the Evaluation
        toolkit.
      </p>
      <div className={styles.actions}>
        {error && (
          <ErrorNotice title="Something went wrong">{error}</ErrorNotice>
        )}
        <button
          type="button"
          disabled={busy}
          onClick={subscribe}
          className={styles.submit}
        >
          Subscribe for $5/mo
        </button>
        <a href="/account" className={styles.secondaryLink}>
          Not now
        </a>
      </div>
    </SplitPage>
  );
};
