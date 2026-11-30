import React, { useEffect, useState } from "react";
import styles from "./auth-page.module.css";
import { ErrorNotice } from "../components/error-notice";
import { getUser, inMacApp, sendToMacApp, signIn, signUp } from "../lib/auth";

const email = {
  name: "email",
  label: "Email",
  type: "email",
  autoComplete: "email",
};

const modes = {
  login: {
    title: "Welcome back",
    action: "Log in",
    submit: signIn,
    fields: [
      email,
      {
        name: "password",
        label: "Password",
        type: "password",
        autoComplete: "current-password",
      },
    ],
    other: { prompt: "New to Scadifier?", label: "Create an account", href: "/register" },
  },
  register: {
    title: "Create account",
    action: "Create account",
    submit: signUp,
    fields: [
      { name: "name", label: "Name", autoComplete: "name" },
      email,
      {
        name: "password",
        label: "Password",
        type: "password",
        autoComplete: "new-password",
        minLength: 8,
      },
    ],
    other: { prompt: "Have an account?", label: "Log in", href: "/login" },
  },
};

// What to say about a failure.
const describe = ({ code, message }) => {
  if (code === "INVALID_EMAIL_OR_PASSWORD") {
    return {
      title: "That didn’t match",
      detail: "Check your email and password, then try again.",
    };
  }
  if (code?.startsWith("USER_ALREADY_EXISTS")) {
    return {
      title: "You already have an account",
      detail: (
        <>
          That email is registered. <a href="/login">Log in instead</a>.
        </>
      ),
    };
  }
  if (code === "UNREACHABLE") {
    return { title: "Can’t reach Scadifier", detail: message };
  }
  return { title: "Something went wrong", detail: message };
};

export const AuthPage = ({ mode }) => {
  const { title, action, submit, fields, other } = modes[mode];
  const [error, setError] = useState(null);
  const [busy, setBusy] = useState(false);

  // Someone already logged in has no use for this page. The Mac app's sheet
  // keeps no cookies, so it always starts logged out.
  useEffect(() => {
    getUser()
      .then((user) => user && window.location.replace("/account"))
      .catch(() => {});
  }, []);

  const onSubmit = async (event) => {
    event.preventDefault();
    setError(null);
    setBusy(true);
    try {
      const values = Object.fromEntries(new FormData(event.target));
      const { token } = await submit(values);
      if (inMacApp) {
        sendToMacApp(token);
      } else {
        window.location.assign("/account");
      }
    } catch (failure) {
      setError(describe(failure));
      setBusy(false);
    }
  };

  const form = (
    <div className={styles.page}>
      <div className={`${styles.column} ${styles.flow}`}>
        {inMacApp && <img src="/app-icon.png" alt="" className={styles.icon} />}
        <h1 className={styles.title}>{title}</h1>

        <form className={styles.form} onSubmit={onSubmit}>
          {error && (
            <ErrorNotice title={error.title}>
              {error.detail}
            </ErrorNotice>
          )}
          {fields.map(({ label, ...input }) => (
            <label key={input.name} className={styles.field}>
              {label}
              <input {...input} required className={styles.input} />
            </label>
          ))}
          <button type="submit" disabled={busy} className={styles.submit}>
            {action}
          </button>
        </form>

        <p className={styles.other}>
          {other.prompt} <a href={other.href}>{other.label}</a>
        </p>
      </div>
    </div>
  );

  if (inMacApp) return <main>{form}</main>;

  return (
    <main className={styles.split}>
      {form}
      <div className={styles.peek}>
        <img src="/screenshot-for-auth.png" alt="" className={styles.shot} />
      </div>
    </main>
  );
};
