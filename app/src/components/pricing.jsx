import React from "react";
import styles from "./pricing.module.css";
import { AiDemo } from "./ai-demo";
import { BRAND_ACCENTS, HeroSquares } from "./hero-squares";

// The subscription's price is also written on the account page's button, and the
// top-up amounts come from api/src/billing/topups.js.
const plans = [
  {
    name: "Editor",
    price: "$0",
    period: "free forever",
    summary: "The whole editor. No catch.",
    features: [
      "Code editor with live 3D preview",
      "Built-in Git with visual diffs",
      "Dimensions and render styles",
      "Drawings and 3D printing",
    ],
    action: "Create an account",
    href: "/register",
  },
  {
    name: "AI + Evaluation",
    price: "$5",
    period: "/ month add-on",
    summary: "Raise your standards.",
    features: [
      "Everything in Editor",
      "AI Assistant to help you design and debug",
      "Evaluation toolbox",
      "Monthly AI usage included",
    ],
    action: "Subscribe",
    href: "/account#subscribe",
    addOn: true,
  },
];

// Hoisted so the grid is not rebuilt on every render.
const NO_ACCENTS = [];

// The hero's grid, in color only for the add-on. These boxes are small, so more
// is going on in each, right up to the middle.
const Preview = ({ addOn }) => (
  <div className={styles.media}>
    <HeroSquares
      accentColors={addOn ? BRAND_ACCENTS : NO_ACCENTS}
      accentRate={0.07}
      initialExtrusionRate={0.2}
      extrusionRate={0.2}
      exclusionRadius={-1}
    />
  </div>
);

export const Pricing = () => (
  <section id="pricing" className={styles.pricing}>
    <h1>Pricing</h1>
    <p className={styles.intro}>
      Scadifier is free software with an optional subscription add on that adds
      some additional features
    </p>
    <div className={styles.plans}>
      {plans.map((plan) => (
        <article
          key={plan.name}
          className={`${styles.plan} ${plan.addOn ? styles.addOn : ""}`}
        >
          <Preview addOn={plan.addOn} />
          <div className={styles.body}>
            <h2 className={styles.name}>{plan.name}</h2>
            <p className={styles.price}>
              <strong>{plan.price}</strong> {plan.period}
            </p>
            <p className={styles.summary}>{plan.summary}</p>
            <ul className={styles.list}>
              {plan.features.map((feature) => (
                <li key={feature}>{feature}</li>
              ))}
            </ul>
            <a className={styles.action} href={plan.href}>
              {plan.action}
            </a>
          </div>
        </article>
      ))}
    </div>
    <div id="ai" className={styles.note}>
      <h1>AI (but only when you reach for it)</h1>
      <p className={styles.intro}>
        AI in Scadifier is a tool, there when you want it and never forced on
        you. Without it, Scadifier is still a joy to use.
      </p>
      <p className={styles.intro}>
        When you do reach for it, it has what it needs to create high quality
        parts: it evaluates its own creations and iterates on them, all on its
        own.
      </p>
      <AiDemo />
    </div>
  </section>
);
