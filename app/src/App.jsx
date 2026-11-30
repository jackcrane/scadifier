import React from "react";
import { AppHeader } from "./components/app-header";
import { LandingPage } from "./pages/landing-page";
import headerStyles from "./components/app-header.module.css";

export default () => (
  <>
    <AppHeader />
    <div className={headerStyles.offset}>
      <LandingPage />
    </div>
  </>
);
