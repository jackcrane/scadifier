// The billing endpoints of api/, for whoever the session cookie names.
async function request(path, body) {
  const response = await fetch(`/v1/billing${path}`, {
    method: body ? "POST" : "GET",
    headers: body && { "Content-Type": "application/json" },
    body: body && JSON.stringify(body),
  });
  const data = await response.json().catch(() => null);
  if (!response.ok) {
    const message = data?.error?.message || `Request failed (${response.status})`;
    throw Object.assign(new Error(message), { status: response.status });
  }
  return data;
}

export const getBilling = () => request("");
// `from` is where leaving Checkout unpaid goes back to, if not the usage page.
export const startCheckout = (from) =>
  request("/checkout", { origin: window.location.origin, from });
// Ends the subscription and closes the account.
export const deleteAccount = () => request("/delete-account", {});
export const confirmCheckout = (sessionId) =>
  request("/checkout/confirm", { session_id: sessionId });
// Anything short of cancelled still has a subscription to sort out.
export const canSubscribe = (subscription) =>
  !subscription ||
  ["canceled", "incomplete_expired", "incomplete"].includes(
    subscription.status,
  );

// Leaves for Stripe Checkout. Never resolves once the browser is going.
export async function goToCheckout(from) {
  const { url } = await startCheckout(from);
  window.location.assign(url);
  await new Promise(() => {});
}

// Leaves for Stripe's billing portal. `from` says where to come back to.
export async function goToPortal(from) {
  const { url } = await request("/portal", {
    origin: window.location.origin,
    from,
  });
  window.location.assign(url);
  await new Promise(() => {});
}

// Reads the subscription from Stripe if this is the way back from the portal.
export async function syncAfterPortal() {
  const url = new URL(window.location.href);
  if (url.searchParams.get("billing") !== "back") return;
  url.searchParams.delete("billing");
  window.history.replaceState(null, "", url);
  await request("/sync", {});
}

// A random UUID. `crypto.randomUUID` is missing on pages served over plain http,
// as through a tunnel.
export const newId = () =>
  "10000000-1000-4000-8000-100000000000".replace(/[018]/g, (digit) =>
    (
      +digit ^
      (crypto.getRandomValues(new Uint8Array(1))[0] & (15 >> (+digit / 4)))
    ).toString(16),
  );

// `id` names the click, so that sending it twice charges once.
export const topUp = (id, amount) => request("/topups", { id, amount });

const money = new Intl.NumberFormat(undefined, {
  style: "currency",
  currency: "USD",
});
export const dollars = (micro) => money.format(micro / 1_000_000);

// Rounded down, so it reads 100% only once the allowance is gone.
export const percent = (value) =>
  value > 0 && value < 1 ? "<1%" : `${Math.floor(value)}%`;

export const date = (value) =>
  new Date(value).toLocaleDateString(undefined, { dateStyle: "long" });
