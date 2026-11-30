import React from "react";
import styles from "./landing-page.module.css";
import heroImage from "../assets/hero-image.png";
import { Hero } from "../components/hero";
import {
  BRAND_ACCENTS,
  HeroSquares,
} from "../components/hero-squares";
import { Bento } from "../components/bento";
import { Pricing } from "../components/pricing";

export const LandingPage = () => (
  <div>
    <div className={styles.heroBackdrop}>
      <HeroSquares
        className={styles.squares}
        accentColors={BRAND_ACCENTS}
        fillWindow
      />
      <div className={styles.heroContent}>
        <Hero />
      </div>
      <div className={styles.section}>
        <img src={heroImage} className={styles.screenshot} />
      </div>
    </div>
    <div id="features" className={styles.features}>
      <Bento>
        <h1>Industry-leading features</h1>
        <p className={styles.intro}>
          Scadifier provides the functions you would expect coming from a
          traditional CAD platform, and includes the tools to raise your
          standards.
        </p>
      </Bento>
      <Pricing />
    </div>
  </div>
);
