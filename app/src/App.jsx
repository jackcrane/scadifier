import React, { useEffect } from "react";
import { AppHeader } from "./components/app-header";
import { Footer } from "./components/footer";
import { LandingPage } from "./pages/landing-page";
import { AuthPage } from "./pages/auth-page";
import { AccountPage } from "./pages/account-page";
import { TopUpPage } from "./pages/top-up-page";
import { WelcomePage } from "./pages/welcome-page";
import { TermsPage } from "./pages/terms-page";
import { PrivacyPage } from "./pages/privacy-page";
import { inMacApp } from "./lib/auth";
import headerStyles from "./components/app-header.module.css";

// Links load a new document, so the path is read once. api/src/app.js lists the
// same paths.
const pages = {
  "/": <LandingPage />,
  "/login": <AuthPage mode="login" />,
  "/register": <AuthPage mode="register" />,
  "/welcome": <WelcomePage />,
  "/account": <AccountPage />,
  "/terms": <TermsPage />,
  "/privacy": <PrivacyPage />,
};

// `#subscribe` is the same page on its way to Checkout, as the Mac app asks it.
const openedAtTopUp =
  window.location.pathname.replace(/\/$/, "") === "/account" &&
  ["#top-up", "#subscribe"].includes(window.location.hash);

export default () => {
  const path = window.location.pathname.replace(/(.)\/$/, "$1");
  // Opened by its address, usage is a page of its own. Reached from the account,
  // it is one of the pages that slide there.
  const page = openedAtTopUp ? <TopUpPage /> : (pages[path] ?? pages["/"]);

  // A link such as /#pricing from another page: the browser looks for the section
  // before it is drawn, so go there once it and the pictures above it are.
  useEffect(() => {
    if (path !== "/" || !window.location.hash) return;
    const images = [...document.images].map((image) => image.decode());
    Promise.allSettled(images).then(() =>
      document.getElementById(window.location.hash.slice(1))?.scrollIntoView(),
    );
  }, [path]);

  if (inMacApp) return page;

  return (
    <div className={headerStyles.shell}>
      <AppHeader />
      <div className={headerStyles.offset}>{page}</div>
      <Footer />
    </div>
  );
};
