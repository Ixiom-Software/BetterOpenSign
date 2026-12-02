import { beforeEach, describe, expect, it, vi } from "vitest";
import { fireEvent, render, waitFor, within } from "@testing-library/react";
import axios from "axios";
import Parse from "parse";
import Login from "./Login";
import { markBetterIDSession } from "../components/pdf/PhoneSign";
import * as kit from "../vendor/signInWithBetterIDButton/browser";

vi.mock("parse", () => ({
  default: { Cloud: { run: vi.fn(async () => null) }, User: { become: vi.fn(async () => ({})) } }
}));
vi.mock("axios", () => ({ default: { get: vi.fn() } }));
vi.mock("react-redux", () => ({ useDispatch: () => vi.fn() }));
const navigate = vi.hoisted(() => vi.fn());
vi.mock("react-router", () => ({
  useNavigate: () => navigate,
  useLocation: () => ({ pathname: window.location.pathname, search: window.location.search, state: null })
}));
// English strings from the real locale file, so the tests read like the page.
vi.mock("react-i18next", async () => {
  const en = (await import("../../public/locales/en/translation.json")).default;
  const t = (k) => k.split(".").reduce((o, p) => o?.[p], en) ?? k;
  return { useTranslation: () => ({ t, i18n: { language: "en" } }) };
});
vi.mock("../constant/Utils", () => ({
  getAppLogo: vi.fn(async () => ({ logo: "" })),
  saveLanguageInLocal: vi.fn(),
  getEnv: () => ({})
}));
vi.mock("../redux/reducers/infoReducer", () => ({ fetchAppInfo: () => ({ type: "x" }) }));
vi.mock("../components/BrandHero", () => ({ default: ({ children }) => <div>{children}</div> }));
vi.mock("../components/pdf/SelectLanguage", () => ({ default: () => null }));
vi.mock("../components/pdf/PhoneSign", () => ({ markBetterIDSession: vi.fn() }));
// The real <betterid-sign-in> element and constant/bsid.js; only the kit's
// extension and bs-id steps are stand-ins.
vi.mock("../vendor/signInWithBetterIDButton/browser", () => ({
  extensionSignIn: vi.fn(),
  hasPendingPasskeySignIn: vi.fn(() => false),
  startPasskeySignIn: vi.fn(() => new Promise(() => {})),
  takePasskeyCallback: vi.fn()
}));

// Newer Node versions shadow jsdom's localStorage with an empty one.
function memoryStorage() {
  const m = new Map();
  return {
    getItem: (k) => (m.has(k) ? m.get(k) : null),
    setItem: (k, v) => m.set(k, String(v)),
    removeItem: (k) => m.delete(k),
    clear: () => m.clear()
  };
}
vi.stubGlobal("localStorage", memoryStorage());

// The button lives in the element's shadow root.
const widget = async () => {
  const el = await waitFor(() => {
    const found = document.querySelector("betterid-sign-in");
    expect(found).not.toBeNull();
    return found;
  });
  return within(el.shadowRoot);
};
const button = async () => (await widget()).getByRole("button", { name: /Sign in with BetterID/ });
const status = async () => (await widget()).getByRole("status");

const run = Parse.Cloud.run;
const session = (token) => ({ sessionToken: token, objectId: "u1", betterid: true });

beforeEach(() => {
  localStorage.clear();
  window.history.replaceState(null, "", "/");
  vi.clearAllMocks();
  kit.hasPendingPasskeySignIn.mockReturnValue(false);
  kit.startPasskeySignIn.mockImplementation(() => new Promise(() => {}));
  run.mockImplementation(async () => null);
  axios.get.mockResolvedValue({ data: null });
});

describe("Sign in with BetterID button", () => {
  it("is the shared widget, for this site's client", async () => {
    render(<Login />);
    await button();
    const el = document.querySelector("betterid-sign-in");
    expect(el.getAttribute("client-id")).toBe("bs-opensign");
    expect(el.getAttribute("redirect-uri")).toBe(window.location.origin + "/auth/bettersign/callback");
  });

  it("shows the phone status while waiting, and stays busy", async () => {
    let finish;
    kit.extensionSignIn.mockImplementation(({ onStatus }) => {
      onStatus("Approve on your phone…");
      return new Promise((r) => (finish = r));
    });
    render(<Login />);
    fireEvent.click(await button());
    await waitFor(async () => expect(await status()).toHaveTextContent("Approve on your phone…"));
    expect(await button()).toBeDisabled();
    finish({ result: "denied" });
    await waitFor(async () => expect(await button()).toBeEnabled());
  });

  it("signed in through the extension: bsextchallenge, bsextlogin, then the session", async () => {
    run.mockImplementation(async (name) =>
      name === "bsextchallenge" ? { challengeId: "ch1", challenge: "CHAL" } : session("r:ext")
    );
    kit.extensionSignIn.mockImplementation(async ({ rp, getChallenge, complete }) => {
      expect(rp).toBe("bs-opensign");
      const challenge = await getChallenge();
      return { result: "ok", value: await complete({ statement: "st", vladSig: "sig", challenge }) };
    });
    render(<Login />);
    fireEvent.click(await button());
    await waitFor(() => expect(markBetterIDSession).toHaveBeenCalledWith(session("r:ext")));
    expect(run).toHaveBeenCalledWith("bsextlogin", { challengeId: "ch1", statement: "st", vladSig: "sig" });
    await waitFor(() => expect(axios.get).toHaveBeenCalled());
    expect(axios.get.mock.calls[0][1].headers["X-Parse-Session-Token"]).toBe("r:ext");
  });

  it("denied on the phone: says so", async () => {
    kit.extensionSignIn.mockResolvedValue({ result: "denied" });
    render(<Login />);
    fireEvent.click(await button());
    await waitFor(async () => expect(await status()).toHaveTextContent("Sign-in was denied on your phone."));
    expect(markBetterIDSession).not.toHaveBeenCalled();
  });

  it("refused by the server: shows its message", async () => {
    kit.extensionSignIn.mockResolvedValue({
      result: "failed",
      error: new Error("This BetterID identity isn't linked to an account.")
    });
    vi.spyOn(console, "error").mockImplementation(() => {});
    render(<Login />);
    fireEvent.click(await button());
    await waitFor(async () => expect(await status()).toHaveTextContent(/isn't linked to an account/));
    expect(markBetterIDSession).not.toHaveBeenCalled();
  });

  it("no account: off to the no-account page, which points to the store", async () => {
    kit.extensionSignIn.mockResolvedValue({
      result: "failed",
      error: Object.assign(new Error("You don't have a Better DocSign account yet."), { code: 4404 })
    });
    render(<Login />);
    fireEvent.click(await button());
    await waitFor(() => expect(navigate).toHaveBeenCalledWith("/no-account", { replace: true }));
    expect(markBetterIDSession).not.toHaveBeenCalled();
  });

  it("back from bs-id with no account: off to the no-account page", async () => {
    window.history.replaceState(null, "", "/auth/bettersign/callback?code=c&state=s");
    kit.hasPendingPasskeySignIn.mockReturnValue(true);
    kit.takePasskeyCallback.mockReturnValue({ code: "c", codeVerifier: "v", nonce: "n", redirectUri: "x" });
    run.mockImplementation(async () => {
      throw Object.assign(new Error("You don't have a Better DocSign account yet."), { code: 4404 });
    });
    render(<Login />);
    await waitFor(() => expect(navigate).toHaveBeenCalledWith("/no-account", { replace: true }));
    expect(window.location.pathname).toBe("/");
  });

  it("extension unavailable: off to bs-id's passkey page, busy until the page leaves", async () => {
    kit.extensionSignIn.mockResolvedValue({ result: "unavailable" });
    render(<Login />);
    fireEvent.click(await button());
    await waitFor(() => expect(kit.startPasskeySignIn).toHaveBeenCalledWith({
      bsIdUrl: "https://id.betterid.net",
      clientId: "bs-opensign",
      redirectUri: window.location.origin + "/auth/bettersign/callback",
      passkeyOnly: true
    }));
    expect(await button()).toBeDisabled();
  });

  it("back from bs-id: finishes through bsidlogin and leaves the callback path", async () => {
    window.history.replaceState(null, "", "/auth/bettersign/callback?code=c&state=s");
    const cb = { code: "c", codeVerifier: "v", nonce: "n", redirectUri: window.location.origin + "/auth/bettersign/callback" };
    kit.hasPendingPasskeySignIn.mockReturnValue(true);
    kit.takePasskeyCallback.mockReturnValue(cb);
    run.mockImplementation(async (name) => (name === "bsidlogin" ? session("r:pk") : null));
    render(<Login />);
    await waitFor(() => expect(markBetterIDSession).toHaveBeenCalledWith(session("r:pk")));
    expect(run).toHaveBeenCalledWith("bsidlogin", cb);
    expect(window.location.pathname).toBe("/");
    expect(window.location.search).toBe("");
    await waitFor(() => expect(axios.get).toHaveBeenCalled());
    expect(axios.get.mock.calls[0][1].headers["X-Parse-Session-Token"]).toBe("r:pk");
  });
});
