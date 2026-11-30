import React from "react";
import styles from "./landing-page.module.css";
import heroImage from "../assets/hero-image.png";
import { Hero } from "../components/hero";
import { Bento } from "../components/bento";

export const LandingPage = () => (
  <div>
    <Hero />
    <div className={styles.section}>
      <img src={heroImage} className={styles.screenshot} />
    </div>
    <div className={styles.features}>
      <Bento>
        <h1>Industry-leading features</h1>
      </Bento>
    </div>
  </div>
);
