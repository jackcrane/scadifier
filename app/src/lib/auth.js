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

// Set when the page is open in the Mac app's login sheet.
const macApp = window.webkit?.messageHandlers?.scadifier;
export const inMacApp = Boolean(macApp);

// Hands the session to the Mac app, which then closes the sheet.
export const sendToMacApp = (token) => macApp.postMessage(token);
