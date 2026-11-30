# Self-hosted Better DocSign: building and releasing

For us, not customers. Customers follow [docs/SelfHosting.md](../../docs/SelfHosting.md),
which ships in each bundle as its `README.md`. Our own deployment
(Cloudflare + Fly) is [DEPLOYMENT.md](../../DEPLOYMENT.md) and doesn't use any of this.

## What's here

| Path | |
| --- | --- |
| `bundle/` | what a customer downloads: `compose.yml` (images as `__PLACEHOLDERS__`), `Caddyfile`, `.env.example`, `install.sh`, `upgrade.sh`, `backup.sh`, `restore.sh` |
| `build-images.sh` | builds and pushes `better-docsign-web` and `better-docsign-server` (amd64 + arm64) without Docker |
| `build-base.sh` | builds and pushes the server's base image (node + LibreOffice), by hand, with Docker |
| `images.lock` | the bases `build-images.sh` uses, by digest |
| `mklayer.py` | a directory to a reproducible layer tarball (also packs the bundle) |
| `make-bundle.sh` | fills in `compose.yml` and packs `better-docsign-selfhost-<version>.tar.gz` |
| `smoke-test.sh` | checks an installed release |
| `../../.github/workflows/selfhost-release.yml` | on a `v<semver>` tag: images, signatures, SBOMs, bundle, draft release |
| `../../.github/workflows/selfhost-promote.yml` | on publishing that release: moves `<major>.<minor>` and `latest` |
| `../../apps/*/Dockerhubfile` | the same images with Docker, for local builds; keep them in step |

## How the images are built

The org's runners (linux-1/linux-2, x64 WSL) have no Docker and no sudo, and
there's no Linux arm64 runner, so there's no `docker build` and no QEMU. The
images don't need either:

- **web:** `npm ci`, `patch-package` (by hand: npm 11 skips the postinstall)
  and `vite build` run once on the runner; the output is the same on every
  architecture. crane appends it as one layer to `node:22.14.0-bookworm-slim`
  for each platform, sets the user, entrypoint and so on, and joins the two
  into one index. Nothing site-specific is baked in: `apps/OpenSign/entrypoint.sh`
  writes `env.js` from the container's environment (`REACT_APP_SERVERURL`,
  `REACT_APP_APPID`, `REACT_APP_BS_ID_URL`, `REACT_APP_BS_ID_CLIENT_ID`).
- **server:** `npm ci --omit=dev --os=linux --cpu=<x64|arm64> --libc=glibc`
  once per platform (sharp and `@node-rs/bcrypt`, the only native modules,
  come prebuilt per CPU; everything else is JavaScript), appended to the
  **server base** for that platform.
- **server base** (`better-docsign-server-base`): node + LibreOffice, the one
  part that needs `apt-get` on each architecture. `build-base.sh` builds it
  with buildx (Docker Desktop emulates the other architecture), by hand, and
  prints the `SERVER_BASE=` line for `images.lock`. Rebuild it for Debian
  security updates (monthly is plenty) and when LibreOffice needs a fix; each
  tag is a date and is never reused.

Both images run as `node` (uid 1000) in `/usr/src/app`. The layers are
reproducible: sorted, fixed owners, times from the commit (`SOURCE_DATE_EPOCH`).

Each release image is signed with cosign keyless (the workflow's GitHub OIDC
identity, so no signing key to keep) and has an SPDX SBOM from syft per
platform, attested with cosign and attached to the release. crane, cosign and
syft are pinned by version and checksum (`.github/actions/selfhost-tools`);
third-party actions by commit SHA. No Actions artifacts or caches are used
(BetterSignApps `agents.md`).

## Releasing

1. **Base image current?** If `SERVER_BASE` in `images.lock` is more than a
   month old, `deploy/selfhost/build-base.sh` and commit the new line first.
2. **Tag** a commit on `staging` (or a release branch for a patch to an older
   minor): `git tag v1.2.0 && git push origin v1.2.0`. Never move or reuse a
   version tag: `build-images.sh` refuses a version that's already in the
   registry.
3. `selfhost-release` pushes `better-docsign-{web,server}:1.2.0`, signs them
   and makes a **draft** release with the bundle, its `.sha256` and the SBOMs.
4. **Smoke test** on two fresh VMs, one amd64 and one arm64 (any cloud's
   smallest 2 vCPU / 4 GB), each with a DNS name:
   ```sh
   # with the draft's bundle unpacked (gh release download v1.2.0 -p '*.tar.gz*')
   ./install.sh --host <vm name> --email <you> --client-id bs-opensign-selfhost-test
   <repo>/deploy/selfhost/smoke-test.sh /opt/better-docsign
   ```
   `smoke-test.sh` checks health, routing (`/`, deep links, `/api/app`,
   `/api/v1`, the certificates API), `env.js`, migrations, that Mongo and the
   server aren't published, that `addadmin` is closed once there's an admin,
   LibreOffice, and sealing. Then by hand, which it can't do: create the
   admin, sign in with BetterID (the `bs-opensign-selfhost-test` client needs
   the VM's callback registered in bs-id), upload a PDF, sign it, check the
   seal; with `COMPOSE_PROFILES=seal`, the same with the service identity.
   Then `./backup.sh`, `./restore.sh` onto the other VM, and, from the
   previous release, `./upgrade.sh 1.2.0`.
5. **Publish** the draft. `selfhost-promote` checks the images can be pulled
   without a login and moves `1.2` and `latest`.

## One-time setup (not done yet)

- [ ] **First base image:** run `build-base.sh` and commit `SERVER_BASE` to
  `images.lock`. Until then `selfhost-release` fails at "Build and push".
- [ ] **Package visibility:** after the first release pushes them, make
  `better-docsign-web`, `better-docsign-server` and `better-docsign-server-base`
  public (Organization → Packages → package → Package settings → Change
  visibility) and give this repo write access if GitHub didn't link it.
  `selfhost-promote` fails until they're public.
- [ ] **bs-service-identity**, in BetterSignApps: its image is private, amd64
  only and tagged by commit. Customers need it public, multi-arch (or at
  least the guide has to say amd64 only) and with version tags, signed.
  Then set the repo variable `BS_SERVICE_IDENTITY_IMAGE` here (for example
  `ghcr.io/ixiom-software/bs-service-identity:v1.0.0`); without it the bundle
  has no service-identity container and customers seal with a PKCS#12 only.
- [ ] **License issuer:** set the repo variables `LICENSE_ISSUER_VLAD` and
  `LICENSE_ISSUER_KEY` to ship them in the bundle (`license-issuer.env`).
  DocSign doesn't read them yet.
- [ ] **A bs-id client per customer** (`docs/SelfHosting.md` step 4, by
  support for now): a client with the customer's callback
  `https://<host>/auth/bettersign/callback`, `extensionLogin` and the
  `license` setting like `bs-opensign`, deployed by hand (bs-id deploys by
  hand). And a test client for the smoke-test VMs.
- [ ] **docs.betterid.net:** publish `docs/SelfHosting.md` under Products →
  Better DocSign.

## Decisions taken

| Question | Decision | Change it by |
| --- | --- | --- |
| Public images or a pull token per customer | **Public.** AGPL lets anyone run them; the subscription sells sign-in, seats, updates and support | making the packages private and documenting a GHCR read token per customer |
| Phones on our relay or theirs | **Ours** (`relay.betterid.net`), the only option today | packaging bs-fill-relay and documenting `BS_RELAY_URL` |
| bs-id registration per customer origin | **By hand, through support**, within one business day | a self-serve registration API in bs-id |
| Enforcing the $200 deployment fee | **Honour system**: the fee pays for registration, updates and support; nothing checks it | a deployment license checked like seat licenses |
| Support window | **The latest release and the latest of the previous minor** get fixes | the guide, step 11 |
| Building without Docker | crane on the runners, plus a base image built by hand (`build-base.sh`) | a runner with Docker and buildx, then a normal `docker buildx build` |
