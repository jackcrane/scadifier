import React from "react";
import styles from "./error-notice.module.css";

export const SuccessNotice = ({ title, children }) => (
  <div role="status" className={`${styles.notice} ${styles.success}`}>
    <svg viewBox="0 0 24 24" className={styles.icon} aria-hidden="true">
      <circle cx="12" cy="12" r="12" fill="#16a34a" />
      <path
        d="M6.5 12.5l3.7 3.7 7.3-8"
        fill="none"
        stroke="#ffffff"
        strokeWidth="2.5"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
    <div>
      <p className={styles.title}>{title}</p>
      <p className={styles.detail}>{children}</p>
    </div>
  </div>
);
