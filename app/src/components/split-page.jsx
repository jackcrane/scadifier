import React from "react";
import styles from "../pages/auth-page.module.css";

// The content on the left, the app on the right.
// `fromTop` keeps content that changes height from moving up and down.
export const SplitPage = ({ image, fromTop, children }) => (
  <main className={`${styles.split} ${fromTop ? styles.fromTop : ""}`}>
    <div className={styles.page}>
      <div className={`${styles.column} ${styles.flow}`}>{children}</div>
    </div>
    <div className={styles.peek}>
      <img src={image} alt="" className={styles.shot} />
    </div>
  </main>
);
