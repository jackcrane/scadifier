import React from "react";
import styles from "./footer.module.css";
import { BRAND_ACCENTS, HeroSquares } from "./hero-squares";
import { COMPANY, CONTACT } from "../lib/company";

const columns = [
  {
    title: "Product",
    links: [
      ["Features", "/#features"],
      ["Pricing", "/#pricing"],
      ["AI", "/#ai"],
    ],
  },
  {
    title: "Account",
    links: [
      ["Create an account", "/register"],
      ["Log in", "/login"],
      ["Subscribe", "/account#subscribe"],
    ],
  },
  {
    title: "Legal",
    links: [
      ["Terms", "/terms"],
      ["Privacy Policy", "/privacy"],
      ["Contact", `mailto:${CONTACT}`],
    ],
  },
];

// Every page ends on the grid the front page starts on.
export const Footer = () => (
  <footer className={styles.footer}>
    <HeroSquares
      className={styles.squares}
      accentColors={BRAND_ACCENTS}
      exclusionRadius={-1}
    />
    <div className={styles.content}>
      <div className={styles.brand}>
        <p className={styles.name}>
          <img src="/app-icon.png" alt="" />
          Scadifier
        </p>
        <p>The definitive OpenSCAD editor for macOS.</p>
      </div>
      {columns.map((column) => (
        <nav key={column.title} aria-label={column.title}>
          <h2>{column.title}</h2>
          {column.links.map(([label, href]) => (
            <a key={href} href={href}>
              {label}
            </a>
          ))}
        </nav>
      ))}
      <p className={styles.fine}>
        <span>
          © {new Date().getFullYear()} {COMPANY}
        </span>
        <span>‡ Needs the $5/month add-on.</span>
      </p>
    </div>
  </footer>
);
