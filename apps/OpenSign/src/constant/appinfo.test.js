import { afterEach, describe, expect, it } from "vitest";
import { appId_fn, serverUrl_fn } from "./appinfo";

afterEach(() => delete window.RUNTIME_ENV);

// The self-hosted web image is built once and set up when the container
// starts: entrypoint.sh writes window.RUNTIME_ENV (env.js).
describe("runtime settings (env.js)", () => {
  it("takes the app id and server URL from the runtime env", () => {
    window.RUNTIME_ENV = {
      REACT_APP_APPID: "a1b2c3d4e5f6",
      REACT_APP_SERVERURL: "https://sign.acme.example/api/app"
    };
    expect(appId_fn()).toBe("a1b2c3d4e5f6");
    expect(serverUrl_fn()).toBe("https://sign.acme.example/api/app");
  });

  it("falls back to the built-in app id and this origin's /api/app when they're empty", () => {
    window.RUNTIME_ENV = { REACT_APP_APPID: "", REACT_APP_SERVERURL: "" };
    expect(appId_fn()).toBe(process.env.REACT_APP_APPID || "opensign");
    expect(serverUrl_fn()).toBe(
      process.env.REACT_APP_SERVERURL || window.location.origin + "/api/app"
    );
  });
});
