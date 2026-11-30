import React from "react";
import styles from "./app-header.module.css";

// The same on every page.
const links = [
  ["Features", "/#features"],
  ["Pricing", "/#pricing"],
  ["AI", "/#ai"],
];

export const AppHeader = () => (
  <header className={styles.header}>
    <div className={styles.inner}>
      <a href="/" className={styles.brand}>
        <img src="/app-icon.png" alt="" className={styles.icon} />
        <span className={styles.name}>Scadifier</span>
      </a>

      <nav className={styles.nav}>
        {links.map(([label, href]) => (
          <a key={href} href={href} className={styles.link}>
            {label}
          </a>
        ))}
        {/* /login sends anyone already logged in on to their account. */}
        <a href="/login" className={styles.account}>
          Account
        </a>
      </nav>
    </div>
  </header>
);
