import React from "react";
import { AppHeader } from "./components/app-header";
import { LandingPage } from "./pages/landing-page";
import { AuthPage } from "./pages/auth-page";
import { AccountPage } from "./pages/account-page";
import { TopUpPage } from "./pages/top-up-page";
import { WelcomePage } from "./pages/welcome-page";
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
};

// `#subscribe` is the same page on its way to Checkout, as the Mac app asks it.
const openedAtTopUp =
  window.location.pathname.replace(/\/$/, "") === "/account" &&
  ["#top-up", "#subscribe"].includes(window.location.hash);

export default () => {
  const path = window.location.pathname.replace(/(.)\/$/, "$1");
  // Opened by its address, usage is a page of its own. Reached from the account,
  // it is one of the pages that slide there.
  const isTopUp = openedAtTopUp;
  const page = isTopUp ? <TopUpPage /> : (pages[path] ?? pages["/"]);

  if (inMacApp) return page;

  return (
    <>
      <AppHeader
        showAccount={path === "/"}
        split={!isTopUp && ["/login", "/register", "/welcome", "/account"].includes(path)}
      />
      <div className={headerStyles.offset}>{page}</div>
    </>
  );
};
