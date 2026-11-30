import React, { useEffect, useRef, useState } from "react";
import styles from "./auth-page.module.css";
import { ErrorNotice } from "../components/error-notice";
import { SplitPage } from "../components/split-page";
import {
  addPasskey,
  changeEmail,
  changePassword,
  getMonthCost,
  getUser,
  passkeysSupported,
  signOut,
  updateName,
} from "../lib/auth";

const money = new Intl.NumberFormat(undefined, {
  style: "currency",
  currency: "USD",
});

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

// A row that does something.
const Row = ({ label, ...button }) => (
  <div className={styles.row}>
    <button type="button" {...button} className={styles.disclosure}>
      {label}
      <span aria-hidden="true" className={styles.chevron}>
        ›
      </span>
    </button>
  </div>
);

const Field = ({ label, ...input }) => (
  <label className={styles.field}>
    {label}
    <input {...input} required className={styles.input} />
  </label>
);

// The pages that slide past each other, by their address, and how deep each is.
const depths = { "": 0, settings: 1, name: 2, email: 2, password: 2 };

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

const Back = ({ to }) => (
  <div className={styles.row}>
    <a href={`#${to}`} className={styles.back}>
      <span aria-hidden="true" className={styles.chevron}>
        ‹
      </span>
      Back
    </a>
  </div>
);

// A row that leads to another page.
const Link = ({ label, to }) => (
  <div className={styles.row}>
    <a href={`#${to}`} className={styles.disclosure}>
      {label}
      <span aria-hidden="true" className={styles.chevron}>
        ›
      </span>
    </a>
  </div>
);

export const AccountPage = () => {
  const [user, setUser] = useState(null);
  const [cost, setCost] = useState("…");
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
        getMonthCost()
          .then((dollars) => setCost(money.format(dollars)))
          .catch(() => setCost("Unavailable"));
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
      setNotice(arrival.current);
      arrival.current = null;
    };
    window.addEventListener("hashchange", onHashChange);
    return () => window.removeEventListener("hashchange", onHashChange);
  }, []);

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

  const failure = error && (
    <ErrorNotice title={error.title}>{error.detail}</ErrorNotice>
  );

  // A page with one form on it.
  const formPage = (name, onSubmit, fields) => (
    <Pane name={name} view={view}>
      <Back to="settings" />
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
              <div className={styles.row}>
                <div className={styles.line}>
                  AI usage this month
                  <span>{cost}</span>
                </div>
              </div>
              <Link label="Profile & Settings" to="settings" />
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
              <Back to="" />
              <div className={styles.rows}>
                <Link label="Edit name" to="name" />
                <Link label="Change email" to="email" />
                <Link label="Change password" to="password" />
                {passkeysSupported && (
                  <Row
                    label="Add a passkey"
                    disabled={busy}
                    onClick={createPasskey}
                  />
                )}
              </div>
              {view === "settings" && failure}
              <p role="status" className={styles.status}>
                {notice}
              </p>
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
