import React from "react";
import styles from "./app-header.module.css";

export const AppHeader = ({ showAccount, split }) => (
  <header className={`${styles.header} ${split ? styles.split : ""}`}>
    <div className={styles.inner}>
      <a href="/" className={styles.brand}>
        <img src="/app-icon.png" alt="" className={styles.icon} />
        <span className={styles.name}>Scadifier</span>
      </a>

      {/* /login sends anyone already logged in on to their account. */}
      {showAccount && (
        <a href="/login" className={styles.account}>
          Account
        </a>
      )}
    </div>
  </header>
);
