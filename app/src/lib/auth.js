// The account endpoints of api/, on this same origin. The session is a cookie.
async function request(path, body) {
  let response;
  try {
    response = await fetch(`/api/auth/${path}`, {
      method: body ? "POST" : "GET",
      headers: body && { "Content-Type": "application/json" },
      body: body && JSON.stringify(body),
    });
  } catch {
    throw Object.assign(new Error("Check your connection and try again."), {
      code: "UNREACHABLE",
    });
  }
  const data = await response.json().catch(() => null);
  if (!response.ok) {
    const message = data?.message || `Request failed (${response.status})`;
    throw Object.assign(new Error(message), { code: data?.code });
  }
  return data;
}

export const getUser = async () => (await request("get-session"))?.user ?? null;
export const signIn = (fields) => request("sign-in/email", fields);
export const signUp = (fields) => request("sign-up/email", fields);
export const signOut = () => request("sign-out", {});
export const changeEmail = (newEmail) => request("change-email", { newEmail });
export const updateName = (name) => request("update-user", { name });
export const changePassword = (fields) => request("change-password", fields);

// This month's estimated AI cost in dollars. The agent's endpoints take an access
// token, which the session cookie gets.
export async function getMonthCost() {
  const { token } = await request("token");
  const response = await fetch("/v1/agent/usage", {
    headers: { Authorization: `Bearer ${token}` },
  });
  if (!response.ok) throw new Error(`Request failed (${response.status})`);
  return (await response.json()).month_cost_micro_usd / 1_000_000;
}

// Set when the page is open in the Mac app's login sheet.
const macApp = window.webkit?.messageHandlers?.scadifier;
export const inMacApp = Boolean(macApp);

// Hands the session to the Mac app, which then closes the sheet.
export const sendToMacApp = (token) => macApp.postMessage(token);

// Passkeys, through the browser's own calls. The Mac app's sheet can't use them.
export const passkeysSupported =
  !inMacApp &&
  typeof window.PublicKeyCredential?.parseCreationOptionsFromJSON ===
    "function";

export async function addPasskey() {
  const options = await request("passkey/generate-register-options");
  const credential = await navigator.credentials.create({
    publicKey: PublicKeyCredential.parseCreationOptionsFromJSON(options),
  });
  await request("passkey/verify-registration", {
    response: credential.toJSON(),
  });
}

export async function signInWithPasskey() {
  const options = await request("passkey/generate-authenticate-options");
  const credential = await navigator.credentials.get({
    publicKey: PublicKeyCredential.parseRequestOptionsFromJSON(options),
  });
  await request("passkey/verify-authentication", {
    response: credential.toJSON(),
  });
}
