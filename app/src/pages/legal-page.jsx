import React from "react";
import styles from "./legal-page.module.css";
import { BRAND_ACCENTS, HeroSquares } from "../components/hero-squares";

// The shape of the terms and the privacy policy. Both are plain starting drafts
// that a lawyer has not yet reviewed. `sections` is a list of [heading, body].
export const LegalPage = ({ title, sections }) => (
  <main>
    <div className={styles.backdrop}>
      <HeroSquares className={styles.squares} accentColors={BRAND_ACCENTS} />
      <div className={styles.hero}>
        <h1>{title}</h1>
        <p>Last updated November 30, 2026</p>
      </div>
    </div>
    <div className={styles.page}>
      {sections.map(([heading, body], index) => (
        <section key={heading}>
          <h2>
            {index + 1}. {heading}
          </h2>
          {body}
        </section>
      ))}
    </div>
  </main>
);
