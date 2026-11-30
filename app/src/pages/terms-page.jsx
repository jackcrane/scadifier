import React from "react";
import { LegalPage } from "./legal-page";
import { COMPANY, CONTACT } from "../lib/company";

// The price and refund rules here follow api/src/billing/.
const sections = [
  [
    "Agreement",
    <p>
      These terms are an agreement between you and {COMPANY} (“we”, “us”), which
      owns Scadifier, about the Scadifier app, website and services. By using
      them you agree to these terms. If you do not agree, do not use them.
    </p>,
  ],
  [
    "Your account",
    <p>
      You must be at least 13 years old, and if you are under 18 you need a parent
      or guardian’s permission. Give accurate information, keep your login
      secure, and tell us if you think someone else has used your account. You are
      responsible for what happens under it.
    </p>,
  ],
  [
    "Subscriptions and payments",
    <>
      <p>
        The editor is free. The add-on, which includes the AI assistant and the
        evaluation tools, costs $5 a month plus any tax. It renews each month
        until you cancel, which you can do at any time from your account.
        Payments are processed by Stripe.
      </p>
      <p>
        The add-on includes a monthly amount of AI usage. You can buy more as a
        top-up, which does not expire while your account is open. Except where the
        law requires otherwise, payments are not refundable. Closing your account
        ends your subscription immediately, and unused subscription time and
        credits are not refunded. We may change prices, and will give notice
        before a change applies to you.
      </p>
    </>,
  ],
  [
    "Your designs",
    <p>
      Your code and designs are yours. You give us permission to process what you
      send us only as needed to run and protect the service. You are responsible
      for having the right to use what you send.
    </p>,
  ],
  [
    "AI and engineering tools",
    <p>
      AI output and the results of measuring or evaluation tools can be wrong or
      incomplete. They are not engineering advice or certification. Check every
      design yourself before you manufacture, print, sell or rely on it,
      especially where failure could injure someone or damage property.
    </p>,
  ],
  [
    "Acceptable use",
    <p>
      Do not break the law, infringe others’ rights, get around usage limits or
      payment, probe or disrupt the service, access other people’s data, or use
      the service to design weapons or other things meant to cause harm. Our AI
      provider’s usage rules also apply to your use of the assistant.
    </p>,
  ],
  [
    "Other software",
    <p>
      Scadifier includes third-party software, such as OpenSCAD and Git, under
      its own licenses. Nothing here limits your rights under those licenses.
      Scadifier is not affiliated with or endorsed by the OpenSCAD project.
    </p>,
  ],
  [
    "Ending use",
    <p>
      You can stop using Scadifier or close your account at any time. We may
      suspend or close accounts that break these terms, and may change or
      discontinue parts of the service.
    </p>,
  ],
  [
    "Disclaimer and limit of liability",
    <>
      <p>
        The service is provided “as is” and “as available”, without warranties of
        any kind, including merchantability, fitness for a particular purpose and
        non-infringement, to the extent the law allows.
      </p>
      <p>
        To the extent the law allows, we are not liable for indirect, incidental,
        special, consequential or punitive damages, or for lost profits or data.
        Our total liability is limited to the greater of what you paid us in the
        12 months before the claim, or $50.
      </p>
    </>,
  ],
  [
    "Disputes and arbitration",
    <>
      <p>
        Ohio law governs these terms, without regard to conflict of law rules.
        Before starting a case, each side will try for 30 days to resolve the
        dispute informally.
      </p>
      <p>
        <strong>
          Any dispute about these terms or the service will be resolved by binding
          individual arbitration that takes place in Ohio
        </strong>
        , administered by the American Arbitration Association under its consumer
        rules. Either side may instead bring an eligible claim in small claims
        court, or ask a court to stop misuse of intellectual property.
      </p>
      <p>
        <strong>
          You and we give up the right to a jury trial and to take part in a class
          or representative action.
        </strong>
      </p>
    </>,
  ],
  [
    "Changes",
    <p>
      We may update these terms. We will change the date above and give notice of
      important changes. Using Scadifier after a change takes effect means you
      accept it.
    </p>,
  ],
  [
    "Contact",
    <p>
      Questions about these terms go to {COMPANY} at{" "}
      <a href={`mailto:${CONTACT}`}>{CONTACT}</a>.
    </p>,
  ],
];

export const TermsPage = () => (
  <LegalPage title="Terms of Service" sections={sections} />
);
