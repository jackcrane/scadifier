import React from "react";
import styles from "./error-notice.module.css";

export const ErrorNotice = ({ title, children }) => (
  <div role="alert" className={styles.notice}>
    <svg viewBox="0 0 24 24" className={styles.icon} aria-hidden="true">
      <circle cx="12" cy="12" r="12" fill="#dc2626" />
      <path
        d="M12 6.5v7M12 17.2v.1"
        stroke="#ffffff"
        strokeWidth="2.5"
        strokeLinecap="round"
      />
    </svg>
    <div>
      <p className={styles.title}>{title}</p>
      <p className={styles.detail}>{children}</p>
    </div>
  </div>
);
