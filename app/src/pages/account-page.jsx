import React, { useEffect, useState } from "react";
import styles from "./auth-page.module.css";
import { ErrorNotice } from "../components/error-notice";
import { getUser, signOut } from "../lib/auth";

export const AccountPage = () => {
  const [user, setUser] = useState(null);
  const [error, setError] = useState(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    getUser()
      .then((found) =>
        found ? setUser(found) : window.location.replace("/login"),
      )
      .catch((failure) => setError(failure.message));
  }, []);

  const logOut = async () => {
    setError(null);
    setBusy(true);
    try {
      await signOut();
      window.location.assign("/login");
    } catch (failure) {
      setError(failure.message);
      setBusy(false);
    }
  };

  return (
    <main className={styles.page}>
      <div className={styles.column}>
        <h1 className={styles.title}>Account</h1>

        {error && (
          <ErrorNotice title="Something went wrong">{error}</ErrorNotice>
        )}

        {user && (
          <>
            <dl className={styles.details}>
              <dt>Name</dt>
              <dd>{user.name}</dd>
              <dt>Email</dt>
              <dd>{user.email}</dd>
              <dt>Member since</dt>
              <dd>
                {new Date(user.createdAt).toLocaleDateString(undefined, {
                  dateStyle: "long",
                })}
              </dd>
              <dt>User ID</dt>
              <dd>{user.id}</dd>
            </dl>
            <button
              type="button"
              onClick={logOut}
              disabled={busy}
              className={styles.secondary}
            >
              Log out
            </button>
          </>
        )}
      </div>
    </main>
  );
};
