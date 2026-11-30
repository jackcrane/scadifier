import React from "react";
import { LegalPage } from "./legal-page";
import { COMPANY, CONTACT } from "../lib/company";

// Describes what api/ stores and sends on. Keep it true when that changes,
// closing an account in api/src/billing/close.js included.
const sections = [
  [
    "Who we are",
    <p>
      Scadifier is owned by {COMPANY} (“we”, “us”), which is responsible for the
      information described here.
    </p>,
  ],
  [
    "What we collect",
    <ul>
      <li>
        <strong>Account:</strong> your name, email address, and password (stored
        hashed) or passkey.
      </li>
      <li>
        <strong>Sign-ins:</strong> IP address, browser or device details and
        session times.
      </li>
      <li>
        <strong>Payments:</strong> your subscription, top-ups and billing records.
        Card numbers go to Stripe, not to us.
      </li>
      <li>
        <strong>AI assistant:</strong> your messages, the code and files it reads
        or writes, rendered views, images and drawings you attach, and the
        conversation history.
      </li>
      <li>
        <strong>Usage and diagnostics:</strong> AI usage and cost, tools run,
        timings, errors, app and operating system versions, and a device
        identifier.
      </li>
    </ul>,
  ],
  [
    "What stays on your Mac",
    <p>
      Your files are edited, rendered and measured on your Mac. They are not sent
      to us unless a feature needs it, such as when the AI assistant reads them.
      Git sends your work only to the remotes you choose.
    </p>,
  ],
  [
    "How we use it",
    <p>
      To run your account and the features you use, take payment, enforce usage
      limits, fix problems, improve Scadifier, prevent abuse and meet legal
      obligations. We do not sell your personal information.
    </p>,
  ],
  [
    "Who we share it with",
    <p>
      Service providers who help run Scadifier: Anthropic, which processes what
      the AI assistant is sent; Stripe, for payments; our hosting and monitoring
      providers; and Google Fonts, which receives your IP address when a page
      loads its font. We may also share information when the law requires it, to
      protect people or the service, or as part of a sale or merger.
    </p>,
  ],
  [
    "Cookies",
    <p>
      We use cookies needed to keep you logged in. We do not use advertising
      cookies. Stripe sets its own cookies on its checkout and billing pages.
    </p>,
  ],
  [
    "Keeping and deleting",
    <p>
      We keep information as long as needed for the purposes above. Closing your
      account ends your sessions and stops further sign-ins, but its records,
      including your email address, are kept. To ask for them to be deleted,
      email us at{" "}
      <a href={`mailto:${CONTACT}`}>{CONTACT}</a>.
    </p>,
  ],
  [
    "Your choices",
    <p>
      Depending on where you live, you may have the right to see, correct, export
      or delete your personal information, or to object to how it is used. You
      can change your email address in your account. The AI assistant is
      optional.
    </p>,
  ],
  [
    "Security and children",
    <p>
      We take reasonable steps to protect your information, but no system is
      perfectly secure. Scadifier is not for children under 13, and we do not
      knowingly collect their information.
    </p>,
  ],
  [
    "Changes and contact",
    <p>
      We may update this policy and will change the date above. Information may be
      processed in the United States. Send privacy questions and requests to {COMPANY}{" "}
      at <a href={`mailto:${CONTACT}`}>{CONTACT}</a>.
    </p>,
  ],
];

export const PrivacyPage = () => (
  <LegalPage title="Privacy Policy" sections={sections} />
);
