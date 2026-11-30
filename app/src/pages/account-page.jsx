import React, { useEffect, useRef, useState } from "react";
import styles from "./auth-page.module.css";
import { ErrorNotice } from "../components/error-notice";
import { Back, Line, Link, Row } from "../components/rows";
import { SplitPage } from "../components/split-page";
import { UsagePanel, useBilling } from "../components/usage-panel";
import {
  addPasskey,
  changeEmail,
  changePassword,
  getUser,
  passkeysSupported,
  signOut,
  updateName,
} from "../lib/auth";
import {
  canSubscribe,
  dollars,
  deleteAccount,
  goToCheckout,
  goToPortal,
  percent,
  syncAfterPortal,
} from "../lib/billing";

const describe = ({ name, code, message }) => {
  if (name === "InvalidStateError" || code === "PREVIOUSLY_REGISTERED") {
    return {
      title: "Already added",
      detail: "This device has a passkey for your account.",
    };
  }
  // Adding a passkey needs a login from the last day.
  if (code === "SESSION_NOT_FRESH") {
    return {
      title: "Log in again first",
      detail: "Log out and back in, then add the passkey.",
    };
  }
  if (code === "INVALID_PASSWORD") {
    return {
      title: "That didn’t match",
      detail: "Check your current password and try again.",
    };
  }
  if (code === "EMAIL_UNAVAILABLE") {
    return { title: "Email not changed", detail: "Try a different address." };
  }
  return { title: "Something went wrong", detail: message };
};

const Field = ({ label, ...input }) => (
  <label className={styles.field}>
    {label}
    <input {...input} required className={styles.input} />
  </label>
);

// The pages that slide past each other, by their address, and how deep each is.
const depths = {
  "": 0,
  settings: 1,
  "top-up": 1,
  name: 2,
  email: 2,
  password: 2,
  delete: 2,
};

const currentView = () => {
  const view = window.location.hash.slice(1);
  return view in depths ? view : "";
};

// One of those pages. Those less deep than the one in view wait to the left of
// it, and the rest to the right.
const Pane = ({ name, view, children }) => {
  const side = depths[name] < depths[view] ? styles.before : styles.after;
  return (
    <div
      inert={name !== view}
      className={`${styles.pane} ${name === view ? "" : side}`}
    >
      {children}
    </div>
  );
};

export const AccountPage = () => {
  const [user, setUser] = useState(null);
  const { billing, refresh } = useBilling();
  const [billingFailed, setBillingFailed] = useState(false);
  // What the usage page has to say.
  const [usageMessage, setUsageMessage] = useState({});
  // Each page has its own address, so the browser's Back works too.
  const [view, setView] = useState(currentView);
  // What to say on arriving at the next page.
  const arrival = useRef(null);
  const [error, setError] = useState(null);
  const [notice, setNotice] = useState(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    getUser()
      .then((found) => {
        if (!found) return window.location.replace("/login");
        setUser(found);
        syncAfterPortal()
          // The stored copy is shown if Stripe can't be asked.
          .catch(() => {})
          .then(refresh)
          .catch(() => setBillingFailed(true));
      })
      .catch((failure) => setError(describe(failure)));
  }, []);

  useEffect(() => {
    const onHashChange = () => {
      const next = currentView();
      // A form starts out fresh each time. It keeps what was typed while it
      // slides away.
      document.forms[next]?.reset();
      setView(next);
      setError(null);
      setUsageMessage({});
      // Spending since the page loaded shows when usage is looked at.
      if (next === "top-up") refresh().catch(() => {});
      setNotice(arrival.current);
      arrival.current = null;
    };
    window.addEventListener("hashchange", onHashChange);
    return () => window.removeEventListener("hashchange", onHashChange);
  }, [refresh]);

  // Goes back to the settings, having done something.
  const done = (message) => {
    arrival.current = message;
    window.location.hash = "settings";
  };

  // Runs one request, showing how it failed if it did.
  const run = async (action) => {
    setError(null);
    setNotice(null);
    setBusy(true);
    try {
      await action();
    } catch (failure) {
      setError(describe(failure));
    }
    setBusy(false);
  };

  const submit = (action) => (event) => {
    event.preventDefault();
    const values = Object.fromEntries(new FormData(event.target));
    run(() => action(values));
  };

  const saveName = submit(async ({ name }) => {
    await updateName(name);
    setUser((current) => ({ ...current, name }));
    done("Name saved");
  });

  const saveEmail = submit(async ({ email }) => {
    await changeEmail(email);
    // The server answers the same for an address someone else has, so that it
    // can't be used to look people up. Only the account shows what happened.
    const fresh = await getUser();
    if (fresh?.email !== email.toLowerCase()) {
      throw Object.assign(new Error(), { code: "EMAIL_UNAVAILABLE" });
    }
    setUser(fresh);
    done("Email changed");
  });

  const savePassword = submit(async (values) => {
    await changePassword(values);
    done("Password changed");
  });

  const createPasskey = () =>
    run(async () => {
      try {
        await addPasskey();
      } catch (failure) {
        // Dismissing the browser's prompt is not a failure.
        if (failure.name === "NotAllowedError") return;
        throw failure;
      }
      setNotice("Passkey added");
    });

  const logOut = () =>
    run(async () => {
      await signOut();
      window.location.assign("/login");
    });

  const subscribe = () => run(() => goToCheckout());

  // The account is gone, so the page can't be shown again: leave for the front.
  const closeAccount = () =>
    run(async () => {
      await deleteAccount();
      window.location.assign("/");
    });

  let usage = billingFailed ? "Unavailable" : "…";
  if (billing?.subscription?.active) {
    usage = `${percent(billing.period_percent)} used`;
  } else if (billing && canSubscribe(billing.subscription)) {
    usage = (
      <button
        type="button"
        disabled={busy}
        onClick={subscribe}
        className={styles.textLink}
      >
        Not subscribed
      </button>
    );
  } else if (billing) {
    usage = <a href="#top-up">Payment overdue</a>;
  }

  const failure = error && (
    <ErrorNotice title={error.title}>{error.detail}</ErrorNotice>
  );

  // A page with one form on it.
  const formPage = (name, onSubmit, fields) => (
    <Pane name={name} view={view}>
      <Back href="#settings" />
      <form name={name} className={styles.form} onSubmit={onSubmit}>
        {view === name && failure}
        {fields}
        <button type="submit" disabled={busy} className={styles.submit}>
          Save
        </button>
      </form>
    </Pane>
  );

  return (
    <SplitPage image="/screenshot-for-home.png" fromTop>
      <h1 className={`${styles.title} ${styles.name}`}>
        {user?.name ?? "Account"}
      </h1>
      {!user && failure}

      {user && (
        <>
          <p className={styles.email}>{user.email}</p>

          {/* Pages side by side, of which one is in view. */}
          <div className={styles.slider}>
            <Pane name="" view={view}>
              <Line label="AI usage this period" value={usage} />
              {billing?.topup_balance_micro_usd > 0 && (
                <Line
                  label="Top-up balance"
                  value={dollars(billing.topup_balance_micro_usd)}
                />
              )}
              <Link label="Usage & top-ups" href="#top-up" />
              <Link label="Profile & Settings" href="#settings" />
              <div className={styles.row}>
                {view === "" && failure}
                <button
                  type="button"
                  onClick={logOut}
                  disabled={busy}
                  className={styles.secondary}
                >
                  Log out
                </button>
              </div>
            </Pane>

            <Pane name="settings" view={view}>
              <Back href="#" />
              <div className={styles.rows}>
                <Link label="Edit name" href="#name" />
                <Link label="Change email" href="#email" />
                <Link label="Change password" href="#password" />
                {passkeysSupported && (
                  <Row
                    label="Add a passkey"
                    disabled={busy}
                    onClick={createPasskey}
                  />
                )}
                {billing && !canSubscribe(billing.subscription) && (
                  <Row
                    label="Manage billing"
                    disabled={busy}
                    onClick={() => run(() => goToPortal("settings"))}
                  />
                )}
                <Link label="Delete account" href="#delete" />
              </div>
              {view === "settings" && failure}
              <p role="status" className={styles.status}>
                {notice}
              </p>
            </Pane>

            <Pane name="delete" view={view}>
              <Back href="#settings" />
              <div className={styles.form}>
                <p className={styles.explain}>
                  Your account will be closed immediately and your subscription
                  ended. Unused credits will not be refunded.
                </p>
                <p className={styles.explain}>
                  You will not be able to create a new account with the same
                  email address for 90 days.
                </p>
                {view === "delete" && failure}
                <button
                  type="button"
                  disabled={busy}
                  onClick={closeAccount}
                  className={styles.destructive}
                >
                  Confirm
                </button>
              </div>
            </Pane>

            <Pane name="top-up" view={view}>
              <Back href="#" />
              <UsagePanel
                billing={billing}
                refresh={refresh}
                message={usageMessage}
                setMessage={setUsageMessage}
              />
            </Pane>

            {formPage(
              "name",
              saveName,
              <Field
                label="Name"
                name="name"
                autoComplete="name"
                defaultValue={user.name}
              />,
            )}

            {formPage(
              "email",
              saveEmail,
              <Field
                label="New email"
                name="email"
                type="email"
                autoComplete="email"
              />,
            )}

            {formPage(
              "password",
              savePassword,
              <>
                <Field
                  label="Current password"
                  name="currentPassword"
                  type="password"
                  autoComplete="current-password"
                />
                <Field
                  label="New password"
                  name="newPassword"
                  type="password"
                  autoComplete="new-password"
                  minLength={8}
                />
              </>,
            )}
          </div>
        </>
      )}
    </SplitPage>
  );
};
