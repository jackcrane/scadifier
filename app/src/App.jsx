import React from "react";
import { AppHeader } from "./components/app-header";
import { LandingPage } from "./pages/landing-page";
import { AuthPage } from "./pages/auth-page";
import { AccountPage } from "./pages/account-page";
import { inMacApp } from "./lib/auth";
import headerStyles from "./components/app-header.module.css";

// Links load a new document, so the path is read once. api/src/app.js lists the
// same paths.
const pages = {
  "/": <LandingPage />,
  "/login": <AuthPage mode="login" />,
  "/register": <AuthPage mode="register" />,
  "/account": <AccountPage />,
};

export default () => {
  const path = window.location.pathname.replace(/(.)\/$/, "$1");
  const page = pages[path] ?? pages["/"];

  if (inMacApp) return page;

  return (
    <>
      <AppHeader
        showAccount={path === "/"}
        split={["/login", "/register", "/account"].includes(path)}
      />
      <div className={headerStyles.offset}>{page}</div>
    </>
  );
};
