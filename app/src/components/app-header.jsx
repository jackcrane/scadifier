import React from "react";
import styles from "./app-header.module.css";

export const AppHeader = () => (
  <header className={styles.header}>
    <div className={styles.inner}>
      <div className={styles.brand}>
        <img src="/app-icon.png" alt="" className={styles.icon} />
        <span className={styles.name}>Scadifier</span>
      </div>

      <button type="button" className={styles.account}>
        Account
      </button>
    </div>
  </header>
);
