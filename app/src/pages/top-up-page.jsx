import React, { useEffect, useState } from "react";
import styles from "./auth-page.module.css";
import { Back } from "../components/rows";
import {
  describeFailure,
  UsagePanel,
  useBilling,
} from "../components/usage-panel";
import { getUser, inMacApp } from "../lib/auth";
import { confirmCheckout, goToCheckout } from "../lib/billing";

// /account#top-up opened by its address: the Mac app's sheet, and the way back
// from Checkout.
export const TopUpPage = () => {
  const { billing, refresh } = useBilling();
  const [message, setMessage] = useState({});

  useEffect(() => {
    const load = async () => {
      if (!(await getUser())) return window.location.replace("/login");
      // Back from Checkout: don't wait for the webhook.
      const url = new URL(window.location.href);
      const session = url.searchParams.get("checkout_session");
      if (session) {
        await confirmCheckout(session);
        url.searchParams.delete("checkout_session");
        window.history.replaceState(null, "", url);
        setMessage({
          success: { title: "Subscribed", detail: "Thanks for subscribing." },
        });
      }
      // Asked to subscribe: straight on to Checkout. A refusal shows here.
      if (url.hash === "#subscribe") {
        window.history.replaceState(null, "", "#top-up");
        await goToCheckout();
      }
      await refresh();
    };
    load().catch((failure) => {
      setMessage(describeFailure(failure));
      refresh().catch(() => {});
    });
  }, [refresh]);

  return (
    <main className={styles.page}>
      <div className={`${styles.column} ${styles.flow}`}>
        <h1 className={styles.title}>Usage</h1>
        {!inMacApp && <Back href="/account" />}
        <UsagePanel
          billing={billing}
          refresh={refresh}
          message={message}
          setMessage={setMessage}
          from="usage-page"
        />
      </div>
    </main>
  );
};
