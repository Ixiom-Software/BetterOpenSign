# Self-hosting Better DocSign

Better DocSign on your own server: your documents and signatures stay on a
machine you run, your people sign in with the BetterID app, and completed
documents are sealed by your own identity. This guide takes you from an empty
server to signed documents, then covers upgrades, backups and licensing.

It's the `README.md` in each release's bundle. The current version is on
[GitHub](https://github.com/Ixiom-Software/BetterOpenSign/blob/staging/docs/SelfHosting.md).

- [What you need](#1-what-you-need)
- [Get the bundle and check it](#2-get-the-bundle-and-check-it)
- [Install](#3-install)
- [Sign in with BetterID](#4-sign-in-with-betterid)
- [Sealing](#5-sealing)
- [Start and create the admin](#6-start-and-create-the-admin)
- [Seats and licenses](#7-seats-and-licenses)
- [The BetterID app](#8-the-betterid-app)
- [Email in (optional)](#9-email-in-optional)
- [Backups](#10-backups)
- [Upgrades](#11-upgrades)
- [Troubleshooting](#12-troubleshooting)
- [Reference](#reference)

---

## 1. What you need

- **A Linux server**, amd64 or arm64: 2 vCPU, 4 GB RAM and 20 GB of disk to
  start. Documents and the database grow with use; watch the disk.
- **Docker Engine 24 or later** with the Compose plugin
  ([install](https://docs.docker.com/engine/install/)): `docker compose version`
  should answer. Also `openssl`, `curl` and `gpg` (for backups); most
  distributions have them.
- **A DNS name** for the site, for example `sign.acme.example`, with an A
  (and/or AAAA) record pointing at the server, and **ports 80 and 443** open to
  the internet. Caddy, in the bundle, gets the TLS certificate from Let's
  Encrypt on the first visit and renews it.
- **An SMTP account** to send signing requests and completed documents, for
  example your mail provider's, Amazon SES, Resend or Postmark. You need the
  host, port, login, password and a From address it's allowed to send as.
- **From us, with your subscription:** your bs-id client id (step 4) and, if
  you use team seats, your license product token (step 7).

## 2. Get the bundle and check it

Each release on the
[releases page](https://github.com/Ixiom-Software/BetterOpenSign/releases) has
`better-docsign-selfhost-<version>.tar.gz` and its `.sha256`.

```sh
V=1.0.0   # the version you're installing
curl -fLO https://github.com/Ixiom-Software/BetterOpenSign/releases/download/v$V/better-docsign-selfhost-$V.tar.gz
curl -fLO https://github.com/Ixiom-Software/BetterOpenSign/releases/download/v$V/better-docsign-selfhost-$V.tar.gz.sha256
sha256sum -c better-docsign-selfhost-$V.tar.gz.sha256     # must print OK
sudo mkdir -p /opt/better-docsign && sudo chown "$USER" /opt/better-docsign
tar -xzf better-docsign-selfhost-$V.tar.gz -C /opt/better-docsign --strip-components=1
cd /opt/better-docsign
```

**The images are signed.** Our release workflow signs every image it builds,
with no key to leak: [cosign](https://docs.sigstore.dev/cosign/system_config/installation/)
checks the signature was made by that workflow for a release tag. `compose.yml`
names each image by tag and digest, so this checks exactly what you'll run:

```sh
for img in $(grep -oE 'ghcr\.io/ixiom-software/better-docsign-[^[:space:]"]+' compose.yml); do
  cosign verify "$img" \
    --certificate-identity-regexp '^https://github\.com/Ixiom-Software/BetterOpenSign/\.github/workflows/selfhost-release\.yml@refs/tags/v' \
    --certificate-oidc-issuer https://token.actions.githubusercontent.com >/dev/null && echo "ok $img"
done
```

Each image also has an SPDX SBOM (its software bill of materials) for each
architecture, attached to the release and attested to that architecture's
image the same way:

```sh
docker buildx imagetools inspect <image from compose.yml>   # lists each platform's digest
cosign verify-attestation --type spdxjson \
  --certificate-identity-regexp '^https://github\.com/Ixiom-Software/BetterOpenSign/\.github/workflows/selfhost-release\.yml@refs/tags/v' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  ghcr.io/ixiom-software/better-docsign-server@<platform digest> >/dev/null && echo ok
```

`mongo` and `caddy` are Docker Official Images, pinned by digest too.
`upgrade.sh` checks signatures itself when cosign is installed.

The images are public: no registry login is needed to pull them.

## 3. Install

```sh
./install.sh --host sign.acme.example --email you@acme.example
```

`--email` is where Let's Encrypt sends certificate notices. If you already
have your bs-id client id, add `--client-id <id>`. `install.sh`:

1. checks Docker, Compose and openssl;
2. writes `.env` (mode 600) from `.env.example`, with new random values for
   `APP_ID`, `MASTER_KEY`, `MONGO_PASSWORD`, `BS_LOGIN_SECRET` and
   `BS_SERVICE_IDENTITY_TOKEN`, and a self-signed sealing certificate
   (`PFX_BASE64`, `PASS_PHRASE`; step 5);
3. pulls the images, starts them and waits until they're healthy (the first
   start runs the database migrations: a minute or two);
4. prints the next steps.

**`.env` is this site's key.** It has the master key (full access to all data)
and the database password. Keep a copy somewhere safe; backups include it,
encrypted.

Then **fill in email**: the `SMTP_*` settings in `.env` (`SMTP_HOST`,
`SMTP_PORT`, `SMTP_USERNAME`, `SMTP_PASS`, `SMTP_USER_EMAIL` as the From
address), and apply it:

```sh
docker compose up -d
docker compose logs server | grep -i smtp    # "Please provide valid SMTP credentials" means it didn't connect
```

Every setting is in `.env.example`, commented. After any change to `.env`, run
`docker compose up -d`. `SERVER_URL`, `PUBLIC_URL`, `MONGODB_URI` and
`BS_API_ORIGIN` aren't in `.env`: `compose.yml` derives them from
`DOCSIGN_HOST` and `MONGO_PASSWORD`, so they can't disagree.

## 4. Sign in with BetterID

People sign in with the BetterID app, through BetterID's sign-in service
(`https://id.betterid.net`). It sends them back only to addresses registered
for your site, so we register yours:

1. Email **contact@betterid.net** from the address on your subscription, with
   your hostname and this redirect URI:
   `https://sign.acme.example/auth/bettersign/callback`
2. We reply with your **client id**, within one business day.
3. Put it in `.env` as `BS_ID_CLIENT_ID=...` and run `docker compose up -d`.

Until then the sign-in button can't complete. If you change hostname later,
ask us to register the new one first (step 12, "redirect mismatch").

## 5. Sealing

When a document is completed, the server seals the PDF with a digital
signature, so anyone can tell it hasn't changed since. Pick one:

### (a) Your own service identity (recommended)

A BetterID identity that belongs to your site: the seal says it was your
server, with a key that never leaves it.

```sh
# 1. Turn on the service-identity container: in .env set
#      COMPOSE_PROFILES=seal
#    (install.sh already made BS_SERVICE_IDENTITY_TOKEN). Optional: the name
#    on your seals, BS_SERVICE_SIGNER_NAME=Acme Inc.
# 2. Create the identity, once
docker compose run --rm service-identity init --data-dir /data
```

`init` prints the identity's **VLAD** and its **recovery key**. Store the
recovery key offline (a password manager or printed, in a safe), **not** on
this server: it's what lets you replace the identity's keys if the server is
ever compromised, and nobody, including us, can recover it for you.

```sh
# 3. Seal with it: in .env set
#      SEAL_BACKEND=bs-service-identity
docker compose up -d
# 4. Check: prints JSON with the identity's VLAD
docker compose exec server node -e "fetch(process.env.BS_SERVICE_IDENTITY_URL + '/v1/identity', { headers: { authorization: 'Bearer ' + process.env.BS_SERVICE_IDENTITY_TOKEN } }).then(r => r.text()).then(console.log)"
```

While you try it out, `SEAL_FALLBACK=p12` seals with the certificate in (b)
if the service fails (logged as `seal_fallback`); remove it once there are
none. The identity's data is in the `service-identity-data` volume, which
`backup.sh` includes.

The seal's certificate is issued by the identity itself, so Adobe Reader shows
it as not trusted unless you add it to Reader's trusted certificates.

### (b) A PKCS#12 certificate

`install.sh` made a self-signed one, so documents can be completed from the
start; Adobe Reader shows it as untrusted. For trusted seals, use a
certificate from a CA in Adobe's trust list (AATL):

```sh
# in .env
PFX_BASE64=<base64 -w0 your-cert.p12>
PASS_PHRASE=<its passphrase>
docker compose up -d
```

`SEAL_BACKEND` empty (or `p12`) uses it. A tenant's own certificate, uploaded
in the app, is always used for that tenant's documents.

## 6. Start and create the admin

`install.sh` started everything. From then on:

```sh
docker compose up -d       # start, or apply a change to .env
docker compose ps          # each service "healthy" (service-identity has no health check)
docker compose down        # stop (data stays in the volumes)
```

**Create the admin**, the first account and the one that manages the rest:

1. Open `https://sign.acme.example/addadmin` and fill in your name, email and
   company. (The password isn't used to sign in: Better DocSign accounts sign
   in only with BetterID. Pick anything long.) You're signed in.
2. **Link your BetterID**: in a private window, open
   `https://sign.acme.example` and sign in with BetterID. It's refused (no
   account yet) and recorded.
3. Back in the first window: **Users** → **BetterID identities**. Your attempt
   is listed as "Sign-in attempt"; link it to your account and turn it on.
4. Sign in with BetterID again: you're in, as the admin.

Once there's an admin, `/addadmin` refuses everyone. Add people on the Users
page and link their BetterID the same way, or let team seats create their
accounts (step 7).

## 7. Seats and licenses

Your subscription includes Better DocSign seats for your team in BetterID.

- **Your people join your team** in the BetterID app with your team's join
  code: Settings → Account → Teams. Each takes a seat (if your team approves
  requests to join, approve them on the Team seats card or in the BetterID
  app).
- **Their seat comes with their sign-in.** BetterID's sign-in service checks
  the person's license and includes it in what it sends back; this server
  trusts that because it's signed by BetterID. It doesn't call BetterID
  otherwise.
- **Turn it on** in `.env`, then `docker compose up -d`:

  | Setting | |
  | --- | --- |
  | `BS_LICENSE_PROVISIONING=true` | someone with a seat and no account gets one on their first sign-in, in an organization for your team |
  | `BS_LICENSE_REQUIRED=true` | accounts in your team's organization need a valid seat to sign in. Turn on once everyone signs in with one |
  | `LICENSE_PRODUCT_TOKEN` | from your subscription: shows the **Team seats** card on the Users page (seats used, join code, members, requests to join) |

  New accounts log `bslicense_account_created`; refusals log
  `bsidlogin_no_seat`. Someone removed from your team keeps signing in until
  their seat runs out (at most a day) when `BS_LICENSE_REQUIRED` is on, and
  until you turn their BetterID link off on the Users page when it isn't.
- **Offline license checks:** the bundle ships BetterID's license issuer
  (`LICENSE_ISSUER_VLAD`, `LICENSE_ISSUER_KEY`, written into `.env` by
  `install.sh` when the release has them), for checking licenses on this
  server with no call to BetterID. Better DocSign doesn't read them yet; a
  later release does, with no change needed from you.

## 8. The BetterID app

Your people add your site in the BetterID app: **Settings → Better DocSign →
Sites → Add**, and enter `https://sign.acme.example`. (This needs a BetterID
app version with self-hosted sites; until then, signing in on the website
with the app still works.)

"Sign on phone" reaches their phones through BetterID's relay,
`https://relay.betterid.net`, which passes requests between this server and
the app. Each request is signed by this server, and the app checks the
signature against `https://<host>/api/v1/relay-key`, so the relay can't
change one unnoticed. That's the default and the only option today; a relay
you run yourself isn't packaged yet.

## 9. Email in (optional)

People can email a PDF to a personal address and find it in Better DocSign as
a draft. That needs inbound mail for a domain you control, posted to this
server. The way we run it, with a Cloudflare Email Worker, is
[`deploy/cloudflare-inbound-mail`](https://github.com/Ixiom-Software/BetterOpenSign/tree/staging/deploy/cloudflare-inbound-mail)
([how it works](https://github.com/Ixiom-Software/BetterOpenSign/blob/staging/DEPLOYMENT.md#emailing-pdfs-in)):

- in the Worker's `wrangler.jsonc`, `API_URL` is `https://sign.acme.example/api`;
- `BS_INBOUND_MAIL_SECRET` is the same random value in the Worker and `.env`
  (`openssl rand -hex 32`);
- `BS_INBOUND_MAIL_DOMAIN` in `.env` is your inbound domain, for example
  `in.acme.example`, with its MX records pointing at your mail service.

Without `BS_INBOUND_MAIL_SECRET`, the feature is off.

## 10. Backups

`backup.sh` writes one encrypted file with everything needed to rebuild the
site: the database (`mongodump`), the documents (the files volume), the
service identity's data (if it runs), `.env` and `compose.yml`.

```sh
./backup.sh                     # into ./backups, keeps the newest 14
./backup.sh --to /mnt/backup --keep 30
```

The first run makes `backup.key`, the passphrase the backups are encrypted
with (gpg, AES-256). **Copy `backup.key` somewhere safe, off this server**:
without it, the backups can't be read. Then run it nightly (`crontab -e`):

```
15 3 * * * cd /opt/better-docsign && ./backup.sh >> backups/backup.log 2>&1
```

…and copy `backups/` off the server too (rsync, rclone, your backup system):
a backup that only lives on the server goes with it. The service identity is
stopped for a few seconds while it's copied; nothing else is interrupted.

### Restoring

On this server or a new one:

1. New server: install Docker, then unpack **the same version's** bundle in
   `/opt/better-docsign` (step 2). Don't run `install.sh`.
2. Copy the backup and `backup.key` there.
3. `./restore.sh backups/better-docsign-<time>.tar.gpg --key backup.key`

It puts back `.env` and `compose.yml` (keeping this server's as
`*.before-restore.*`), the database, the documents and the service identity,
and starts everything. On a new server, then point the hostname's DNS at it.
Test a restore on a spare VM once, before you need it.

## 11. Upgrades

1. Read the release notes on the
   [releases page](https://github.com/Ixiom-Software/BetterOpenSign/releases):
   anything to do before or after is there.
2. `./upgrade.sh <version>`, for example `./upgrade.sh 1.1.0`. It downloads
   the bundle, checks its checksum (and the image signatures, with cosign),
   backs up, replaces the bundle's files (`.env` is never touched), lists new
   settings in `.env.example` that your `.env` doesn't have, pulls and
   restarts. Database migrations run when the server starts.
3. Check `docker compose ps` and sign in.

**Rolling back:** restore the backup `upgrade.sh` made first (the newest in
`backups/`): `./restore.sh backups/<that file> --key backup.key`. It brings back
the old `compose.yml`, so the old images, and the database as it was before
the migrations. Anything done after the upgrade is lost, so roll back soon or
not at all.

**Which versions get fixes:** security and bug fixes go into the latest
release and the latest release of the previous minor version (with 1.4.x
current: 1.4 and 1.3). Older versions: upgrade.

## 12. Troubleshooting

```sh
docker compose ps                       # what's running and healthy
docker compose logs --tail 200 server   # or web, caddy, mongo, service-identity
docker compose logs -f server | grep -E 'bsidlogin_|bslicense_|seal_'
```

Health, from the server itself or anywhere:

| Check | Expect |
| --- | --- |
| `curl https://<host>/` | the app (HTML) |
| `curl https://<host>/api/app/health` | `{"status":"ok"}` |
| `curl https://<host>/env.js` | your `REACT_APP_APPID` and bs-id settings |

Server log events (JSON lines):

| Event | Meaning |
| --- | --- |
| `bsidlogin_denied` | a BetterID identity with no linked account tried to sign in; link it on the Users page |
| `bsidlogin_no_seat`, `bsextlogin_no_seat`, `bsapi_token_no_seat` | refused: no valid seat (`BS_LICENSE_REQUIRED`) |
| `bsidlogin_provision_failed` | a seat holder's account couldn't be created (for example, no admin yet) |
| `bslicense_account_created`, `bslicense_team_created` | team seats at work |
| `seal_fallback` | the service identity failed and the PKCS#12 sealed instead |
| `relay_unreachable`, `relay_refused` | "Sign on phone" couldn't reach the relay |

Common failures:

- **The site doesn't load, or TLS errors.** `docker compose logs caddy`.
  "challenge failed" or "timeout": the hostname doesn't point at this server,
  or ports 80/443 are blocked (cloud firewall, `ufw`). Check with
  `dig +short <host>` and from outside, `curl -v http://<host>/`. Let's
  Encrypt limits retries: fix DNS first, then `docker compose restart caddy`.
- **Sign in with BetterID shows an error about the redirect or client.** The
  client id in `.env` is wrong or empty, or the hostname isn't the one we
  registered. Check `curl https://<host>/env.js` shows your client id; if you
  changed hostname, ask us to register it (step 4).
- **"This account doesn't have a Better DocSign seat."** The gate is on and
  the person has no valid seat: they join your team in the app, or you add a
  seat.
- **Signed in with BetterID, then sent to a page about getting an account.**
  Their identity isn't linked: link it on the Users page, or turn on
  `BS_LICENSE_PROVISIONING` for seat holders.
- **Signers don't get emails.** `docker compose logs server | grep -i smtp`.
  Check the `SMTP_*` settings: port 465 is TLS from the start, 587 STARTTLS;
  `SMTP_USERNAME` is required for a login; your provider must allow
  `SMTP_USER_EMAIL` as the sender (SPF/DKIM for its domain).
- **The server isn't healthy after an upgrade.** `docker compose logs server`
  shows the migration that failed. Roll back (step 11) and contact us with the
  log.

Support: **contact@betterid.net**, with your version (`cat VERSION`) and the
relevant log lines (check them for anything private first).

---

## Reference

### What runs

| Container | Image | |
| --- | --- | --- |
| `caddy` | `caddy:2` | ports 80/443, TLS; `/api/*` to the server, the rest to the web app |
| `web` | `ghcr.io/ixiom-software/better-docsign-web` | the app; writes `env.js` from its environment at start |
| `server` | `ghcr.io/ixiom-software/better-docsign-server` | Parse Server, the API and LibreOffice (Word to PDF) |
| `mongo` | `mongo:7` | the database; no port published |
| `service-identity` | `ghcr.io/ixiom-software/bs-service-identity` | sealing, with `COMPOSE_PROFILES=seal` |

| Volume | Holds | In backups |
| --- | --- | --- |
| `better-docsign_mongo-data` | the database | yes (`mongodump`) |
| `better-docsign_docsign-files` | documents and email templates | yes |
| `better-docsign_service-identity-data` | the service identity's log and keys | yes |
| `better-docsign_caddy-data` | TLS certificates | no (Caddy gets new ones) |

### The bundle

| File | |
| --- | --- |
| `compose.yml` | the containers, images by tag and digest |
| `Caddyfile` | TLS and routing for `DOCSIGN_HOST` |
| `.env.example` | every setting, commented; `install.sh` copies it to `.env` |
| `install.sh`, `upgrade.sh`, `backup.sh`, `restore.sh` | as above; each has `--help` |
| `license-issuer.env` | BetterID's license issuer (step 7), when the release has it |
| `VERSION`, `README.md` | this release's version, and this guide |

### Rate limits and the proxy

Sign-in is rate limited per client address (`BS_API_AUTH_RATE_PER_MIN`,
default 30 a minute). Caddy passes the client's address to the server and
replaces anything the client sent, so the limit is per client, not shared.
If you put another proxy or load balancer in front of Caddy, that proxy's
address is what Caddy sees: configure Caddy's
[`trusted_proxies`](https://caddyserver.com/docs/caddyfile/options#trusted-proxies)
for it, or every client shares one limit.

### Source

Better DocSign is a fork of [OpenSign](https://github.com/OpenSignLabs/OpenSign),
under the AGPL: the source of every release is the tag of the same name in
[Ixiom-Software/BetterOpenSign](https://github.com/Ixiom-Software/BetterOpenSign).
