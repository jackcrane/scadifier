import React from "react";
import styles from "../pages/auth-page.module.css";

const Chevron = ({ children = "›" }) => (
  <span aria-hidden="true" className={styles.chevron}>
    {children}
  </span>
);

export const Back = ({ href }) => (
  <div className={styles.row}>
    <a href={href} className={styles.back}>
      <Chevron>‹</Chevron>
      Back
    </a>
  </div>
);

// A row that does something.
export const Row = ({ label, ...button }) => (
  <div className={styles.row}>
    <button type="button" {...button} className={styles.disclosure}>
      {label}
      <Chevron />
    </button>
  </div>
);

// A row that does something only once confirmed: choosing it puts a button where
// the chevron was.
export const ConfirmRow = ({ label, armed, busy, onChoose, onConfirm }) => (
  <div className={`${styles.row} ${styles.confirmable}`}>
    <button
      type="button"
      aria-expanded={armed}
      disabled={busy}
      onClick={onChoose}
      className={styles.disclosure}
    >
      {label}
      {!armed && <Chevron />}
    </button>
    {armed && (
      <button
        type="button"
        disabled={busy}
        // The second click of a double click, landing here, confirms nothing.
        onClick={(event) => event.detail < 2 && onConfirm()}
        className={styles.confirm}
      >
        Confirm
      </button>
    )}
  </div>
);

// A row that leads to another page.
export const Link = ({ label, href }) => (
  <div className={styles.row}>
    <a href={href} className={styles.disclosure}>
      {label}
      <Chevron />
    </a>
  </div>
);

// A row that tells something.
export const Line = ({ label, value }) => (
  <div className={styles.row}>
    <div className={styles.line}>
      {label}
      <span>{value}</span>
    </div>
  </div>
);
