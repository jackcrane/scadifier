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
export const startCheckout = () =>
  request("/checkout", { origin: window.location.origin });
export const confirmCheckout = (sessionId) =>
  request("/checkout/confirm", { session_id: sessionId });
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
