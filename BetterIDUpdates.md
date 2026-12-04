# BetterID Updates

Changes this fork (Better DocSign) makes on top of upstream OpenSign. Hosting and
operations are covered in [DEPLOYMENT.md](DEPLOYMENT.md).

- [Change log](#change-log)
- [Home page and sign-in](#home-page-and-sign-in)
  - [Sign in with BetterID](#sign-in-with-betterid)
  - [What a VLAD signs to log in](#what-a-vlad-signs-to-log-in)
  - [Recipients: the emailed signing link](#recipients-the-emailed-signing-link)
  - [No username/password sign-in](#no-usernamepassword-sign-in)
  - [Brand UI](#brand-ui)
  - [Branding: name, logo and contacts](#branding-name-logo-and-contacts)
- [One-time codes (OTC)](#one-time-codes-otc)
- [API changes](#api-changes)
- [Deploying the sign-in lockdown](#deploying-the-sign-in-lockdown-2026-11-13)
- [Testing the sign-in lockdown](#testing-the-sign-in-lockdown-2026-11-13)
- [Changes from upstream OpenSign](#changes-from-upstream-opensign)
- [Follow-ups](#follow-ups)

---

## Change log

Entries before 2026-11-23 were written when the product was BetterSign; their
product names now read BetterID. Old addresses and stored values in them are kept
as they were.

### 2026-12-04: Team seats need a session that signed in with BetterID

- **Fix (security, partial):** the Team seats functions (`bsLicenseAdmin.js`,
  `actingVlad`) used the account's only active `bs_Identity` link when the
  session wasn't a Sign in with BetterID one, or when its VLAD was no longer
  linked. Any Admin or OrgAdmin can link any VLAD with no active link to their
  own account (Users page), so one could turn their own link off, link another
  team admin's VLAD (VLADs are on completion certificates) and manage that
  team's seats as them: the license service takes `X-Acting-Vlad` on trust.
  Now Team seats needs a session that the VLAD signed in with
  (`bsIdSessionVlad`); a link alone no longer counts. **Not closed:** a
  captured VLAD's next sign-in still gives the capturing admin such a session
  (they can read their account's session tokens), so they can act as it in
  Team seats and Sign on phone. Only the #648 fix closes that (Follow-ups,
  "An admin's link isn't proof that the VLAD agreed"; BetterSignApps#648,
  #834). Today only the operator's own admins can link (self sign-up and seat
  provisioning are off), so this matters once either is on.
- **Admins on older sessions sign in again:** a session from before
  `bs_WebSession` (2026-11-15), or one whose BetterID session couldn't be
  recorded, now gets "Sign out, then sign in again with BetterID to manage team
  seats."
- **Tests:** `spec/bsapi-integration/bslicense.spec.js` (the Team seats admin
  signs in with BetterID; a linked VLAD isn't used, from a plain session or
  after the admin turns their own link off).

### 2026-12-02: sign-in statements may say `nearby` (protocol v1.11)

- **Button re-vendored** from BetterSignApps `server/signInWithBetterIDButton`
  (branch `immediacy/direct-messaging-replaces-web-passkeys-9ea0e9db`, not yet
  merged there, so the stamps read commit `45efc195`, the branch's base) into
  both `vendor/signInWithBetterIDButton/` copies.
- **Server:** the BetterID app adds `nearby: true` to the bs-login statement
  when the request reached the phone over Bluetooth. The old decoder took
  exactly nine keys and no CBOR booleans, so `bsextlogin` refused those
  statements. The new one accepts `nearby: true` (and nothing else for that
  key). `bsextlogin` doesn't set `requireNearby`: statements with or without
  `nearby` sign in as before.
- **Browser:** the button asks the extension whenever it answers, without an
  earlier "Remember this browser" link (the phone approves a first sign-in to
  the site itself); an older app's `no-link` still falls back to the passkey.
  The fallback goes to bs-id's passkey page directly (`bs_passkey=1`), since
  the button already tried the extension. A `nearby-required` refusal also
  falls back to the passkey (unused here).
- Tests: `src/pages/Login.test.jsx` expects `passkeyOnly: true` on the fallback.

### 2026-12-02: an OrgAdmin stays in their organization; team admins follow the license service

License teams' organizations share the hosted site's tenant, and each team's
admin is an OrgAdmin (2026-11-27), so before `BS_LICENSE_PROVISIONING` goes
on, nothing an OrgAdmin or a member can do may reach another organization or
the tenant Admin. This closes two Follow-ups ("An org admin can sign in as
the tenant admin", "Users can change their own role") and two team seat gaps
(issue #38).

- **BetterID identities** (`adminScope`, `bsIdentityAdmin.js`): an OrgAdmin
  gets only their own organization's accounts, never the tenant Admin's, so
  they can only list, link, change or remove links to those (and the
  unassigned sign-in attempts, as before). An OrgAdmin with no organization is
  refused. Team seats (`bsLicenseAdmin.js`) uses the same scope to name seat
  holders.
- **Role, tenant, organization, teams and `UserId` of a `contracts_Users` row**
  change only with the master key (`contractsUsersBeforeSave.js`): a session
  can't make itself `contracts_Admin`, move to another organization or join a
  team through the REST API. Saving the same values again is allowed (pages
  resend what they loaded); the profile, tours and `IsDisabled` save as before.
  `adduser` now saves the row with the master key (it checks the caller first).
- **Upstream functions an OrgAdmin could use across the tenant:**
  `getuserlistbyorg` (another organization: the tenant Admin only),
  `resetpassword` (OrgAdmin: their organization only) and `updatetenant` (the
  tenant's email templates go out for every organization: the tenant Admin
  only).
- **The tenant Admin sees every organization's users.** The Users page has an
  organization picker for them when the tenant has more than one (license
  teams are marked); the list, Add user and Edit user then work on that
  organization. New `getorganizations` (tenant Admin only: `[{ objectId,
  name, isActive, licenseTeam, own }]`); `getteams` takes `organizationId`
  (another organization: tenant Admin only, same tenant).
- **A team admin's role follows the license service on each sign-in**, not
  only when the account is made: a bs-id sign-in with a seat for the account's
  own team asks the product API (`GET /v1/product/teams` as that VLAD;
  `syncTeamAdminRole`, `utils/bsLicenseAccounts.js`). Listed as an admin ->
  `contracts_OrgAdmin`; not listed -> `contracts_User`. The tenant Admin is
  never changed, nor anything if the service can't be asked or there's no
  `LICENSE_PRODUCT_TOKEN`. Logged as `bslicense_role_changed`. An OrgAdmin
  set by hand in a team's organization is set back to `contracts_User` on
  their next sign-in unless the license service lists them.
- **License v2 (BetterSignApps, 2026-12-02).** Seats are now one-hour
  certificates from the license CA instead of JWTs with day-long status
  assertions. Nothing here changes: bs-id still puts the same `license`
  (`jti` is the certificate serial, `exp` its notAfter), `entitlements` and
  `team` claims in the id_token, and the product API is the same, except a
  seat's `license_exp` is now `cert_serial` and `cert_not_after` (nothing here
  showed it). Comments, the mock license service and the docs now say so; a
  removed member is stopped within the hour, not the day, with the gate on.
- **`team-seats.*` in every language** (de, es, fr, hi, it, kr), and the
  picker's `users-organization`, `users-license-team`, `users-org-inactive`.
- **Tests:** `spec/bsapi-integration/org-scope.spec.js` (new), the org-admin
  spec in `bsidentity-admin.spec.js` turned back on, role re-check in
  `bslicense.spec.js`, `EditUser.test.jsx`.

### 2026-11-27: team seat licenses

**Deployed 2026-11-27:** API release v25 (`cae53bb`; the
`bs_LicenseTeam` migration ran on boot) and the frontend, with
`LICENSE_PRODUCT_TOKEN` set, so the Users page shows Team seats.
`BS_LICENSE_PROVISIONING` and `BS_LICENSE_REQUIRED` are still off. This
deploy also brought #34's no-account page to the API.

Teams buy seats of Better DocSign at the store; members join in the BetterID
app with the team's join code (BetterSignApps
`docs/Technical/license-seats-design.md`). When bs-id signs someone in for
this site it checks their license and puts it in the id_token:
`license: { jti, team, team_name, product, plan, exp }`, `entitlements` and
`team`. Nothing here changes until the flags below are turned on (DEPLOYMENT.md,
"Team seat licenses").

- **A seat counts** when `license.product` is `docsign`, `entitlements` has
  `docsign.send`, `exp` hasn't passed and the top-level `team` (if present)
  is the license's team (`licenseFromClaims`, `utils/bsLicense.js`). The
  id_token's own signature is what's trusted; the license isn't re-checked.
- **Accounts for seat holders** (`BS_LICENSE_PROVISIONING=true`): a VLAD with
  no account (never linked, or only its recorded sign-in attempts) that signs
  in with a seat gets one. Each license team gets its own organization under
  the site's one tenant (the only tenant admin's, or `BS_LICENSE_TENANT_ID`),
  with an "All Users" team, made on the team's first sign-in and remembered in
  `bs_LicenseTeam` (master key only, unique `LicenseTeam`; two first
  sign-ins at once end up with one). The account: role `contracts_User`
  (`contracts_OrgAdmin` if the license service's product API, asked as that
  VLAD, lists the team among those it administers, so a team's admin can use
  Team seats; skipped without `LICENSE_PRODUCT_TOKEN` or if the service
  can't be asked), the
  id_token's `email` and `name` if it has them, otherwise
  `<16 hex of SHA-256(VLAD)>@users.betterid.invalid` and "BetterID user". An
  email that already has an account is never reused: the new account gets the
  placeholder, so nobody signs in to someone else's account by email. The VLAD
  is linked with an active `bs_Identity` row (its recorded sign-in attempt, if
  any, labelled `BetterID team seat`). If anything fails, what was made is
  removed and the sign-in gets the usual no-account page. A link an admin
  turned off is left alone.
- **The license gate** (`BS_LICENSE_REQUIRED=true`): an account in a license
  team's organization signs in through bs-id only with a valid seat for that
  team; otherwise "This account doesn't have a Better DocSign seat." (code 119).
  The extension sign-in (`bsextlogin`) and the desktop API (`/api/v1`) can't
  carry a license, so they refuse those accounts outright: `bsextlogin` with
  the same code and message, `/auth/token` and every call with a token (so
  tokens from before the gate stop too) with `403 no_seat` (`code: 119`, the
  same message). Neither path creates accounts. Accounts in other
  organizations aren't gated anywhere.
- **Removing a seat** at the license service is enforced only by the gate:
  the member's next bs-id sign-in has no valid license (its status assertion
  lasts at most a day; since license v2 on 2026-12-02, a one-hour
  certificate, so within the hour). With `BS_LICENSE_REQUIRED` off, their account here
  keeps working; turn it off on the Users page if needed.
- **Team seats** on the Users page, under BetterID identities: for each team
  the admin's BetterID identity administers at the license service, seats used
  of paid (and how many to remove when more are held than paid for), the join
  code (copy, get a new one), the members (remove) and the people asking to
  join (approve), with "Add seats at store.betterid.net". The cloud functions
  `bslicenseteams`, `bslicenseteam`, `bslicenseremove`, `bslicenseapprove` and
  `bslicenserotate` (`cloud/parsefunction/bsLicenseAdmin.js`; they pass on the
  service's team view, seats with `account` added, `admins`, and the new
  `join_code` and `join_link`) are for
  Admins and OrgAdmins (`adminScope`) and call the license service's product
  API (`LICENSE_URL`, bearer `LICENSE_PRODUCT_TOKEN`) with `X-Acting-Vlad` set
  to the VLAD this session signed in with (never a VLAD that's only linked to
  the account: see 2026-12-04);
  the service decides which teams that VLAD may see and change. Without
  `LICENSE_PRODUCT_TOKEN` the card isn't shown.
- **Code:** `utils/bsLicense.js` (the rules and the product API client),
  `utils/bsLicenseAccounts.js` (organizations and accounts),
  `cloud/parsefunction/bsidlogin.js` (`signInVlad` takes the id_token's
  claims), `cloud/customRoute/bsapi/auth.js` (the gate on `/auth/token` and
  `requireToken`), `bsLicenseAdmin.js`, `bsIdentityAdmin.js` (`adminScope` exported),
  migration `20261126120000-create_bs_licenseteam`; frontend
  `src/components/TeamSeats.jsx`, strings `team-seats.*` (English).
- **Tests:** `spec/bsapi/bsLicense.spec.js`,
  `spec/bsapi-integration/bslicense.spec.js` (the mock bs-id,
  `support/bsid.js`, takes extra id_token claims),
  `src/components/TeamSeats.test.jsx`.

### 2026-11-26: no account? A page that points to the store

- **Signed in with BetterID, but no account here:** the home page now goes to
  `/no-account` instead of showing an error under the button. The page says
  there's no Better DocSign account for this identity, links to the store
  (**store.betterid.net**, `STORE_URL` in `src/constant/brand.js`) to buy one,
  tells people who already have one through their company to ask its admin,
  and repeats the hint about the emailed signing link. Translated in all seven
  languages (`no-account.*`).
- **Which refusals count:** a VLAD with no `bs_Identity` row, or with only its
  recorded sign-in attempts (no row names an account). `bsidlogin` and
  `bsextlogin` refuse those with error code **4404** (`NO_ACCOUNT_CODE` in
  `bsidlogin.js`; the frontend's `BSID_NO_ACCOUNT_CODE`) instead of 101. The
  attempt is still recorded for an admin. A link an admin turned off, a link
  whose account is gone, or a broken (ambiguous) link keep code 101 and their
  message under the button: those people have an account.
- `accountForVlad` (`utils/bsIdentity.js`) marks `inactive` results whose rows
  name no account with `unassigned: true`. The desktop API (`/api/v1`) is
  unchanged.
- **Tests:** `spec/bsapi-integration/bsidlogin.spec.js` and `bsextlogin.spec.js`
  (code 4404; a turned-off link still 101), `src/pages/Login.test.jsx` (both
  sign-in paths go to `/no-account`), `src/pages/NoAccount.test.jsx`.

### 2026-11-25: email PDFs to Better DocSign

- **Your address,** on the profile page ("Email PDFs to Better DocSign"),
  off until you turn it on: `<token>@in.betterid.net`. Each PDF attached to
  an email to it becomes a **draft document** (in Drafts; open it to add
  signers and fields, then send it); to `<token>+template@in.betterid.net`, a
  **template**. One PDF takes the email's subject as its name (without
  `Fwd:`/`Re:`), several take their file names. You get an email with a link
  to each (a system mail, not counted against your mail).
- **Who can send:** your account's email, and any other addresses you add on
  the card (up to 10). The message must also carry a valid **DKIM signature**
  of a domain aligned with `From:` (the same domain, or one under or over it,
  as DMARC aligns), covering the whole body, not rsa-sha1. The backend
  checks it itself (`mailauth`), so nothing in the message or from
  Cloudflare is trusted for it. Gmail, Outlook and most providers sign;
  mail that isn't signed bounces, saying why.
- **The address is the secret:** 20 random base32 characters. "Get a new
  address" replaces it (mail to the old one bounces); the switch turns it off.
- **Limits:** 10 PDFs an email; 25 MB a message (Cloudflare's limit), set by
  `BS_INBOUND_MAIL_MAX_MB` on the backend and `MAX_MESSAGE_MB` on the Worker;
  20 PDFs an address an hour (`BS_INBOUND_MAIL_PER_HOUR`). Each PDF is stored
  as the web form stores an upload (an empty-password encryption removed,
  form fields cleared) and counted against your organization's storage. A
  PDF with a password is skipped and named in the email; an email with no
  usable PDF bounces.
- **Taken once:** per Message-ID and address (an email to both addresses
  makes a draft and a template). The message is claimed before anything is
  made; if making it fails, what was made is undone, so the Worker's retry
  doesn't duplicate it, and a retry while it's still being made is told to
  wait. A claim left by a crash is taken over after 10 minutes.
- **The route:** `POST /inbound/mail`, HMAC-signed with
  `BS_INBOUND_MAIL_SECRET`. Before reading a body it needs a fresh timestamp
  and a well-formed signature, refuses an IP after 10 bad signatures a minute
  (`BS_INBOUND_MAIL_BAD_PER_MIN`), and reads at most 4 bodies at once, so
  large posts without the secret can't fill the machine's memory.
- **How it gets here:** Cloudflare Email Routing, with the subdomain
  `in.betterid.net` added → Email Worker `docsign-inbound`
  (`deploy/cloudflare-inbound-mail/`), which posts the raw message to the
  backend; a 4xx answer is bounced with its reason, a 401 or 5xx retried
  twice. Routing rules match only exact addresses or a zone's catch-all, so
  the Worker is betterid.net's catch-all: other unmatched mail it forwards to
  `FORWARD_TO` (a Worker secret), as the catch-all did before. Setup:
  DEPLOYMENT.md, "Emailing PDFs in".
- **Deleting an account** deletes its addresses and their mail log.
- **Code:** server `cloud/customRoute/inboundMail.js` (the route),
  `cloud/parsefunction/mailInbox.js` (`mailinboxget`, `mailinboxrotate`,
  `mailinboxupdate`, `deleteMailInboxes`), migration
  `20261125120000-create_bs_mail_inbox` (`bs_MailInbox`, `bs_InboundMail`,
  master key only), specs `spec/bsapi-integration/inboundmail.spec.js` and
  `spec/bsapi/inboundWorker.spec.js` (the Worker), dependencies `mailparser`
  and `mailauth`; frontend `src/components/MailInboxCard.jsx` (+ test),
  `src/pages/UserProfile.test.jsx`, strings `mail-inbox.*`.
- **Not yet:** Word files and images (the web form converts them), and
  sending straight to signers named in the email.
- **Deployed 2026-11-26:** `in.betterid.net` added to betterid.net's Email
  Routing and the catch-all set to `docsign-inbound`. DEPLOYMENT.md's step
  for the catch-all now uses the dashboard or the API, since wrangler only
  sets a catch-all to `forward` or `drop`.

### 2026-11-25: assign a PDF for signing in person

- **"Assign to…"** on the Sign in person page, next to Download. Pick a
  colleague and name the document: the PDF, with its blank signature fields,
  becomes a document they sign, in their "Need your sign" list and in their
  BetterID app (`/api/v1`), and they get the usual request email.
- **Who:** active members of your organization in one of your teams, or a team
  under one (`TeamIds[].Ancestors`), you included, with an active BetterID
  link (`bs_Identity`). People without one are listed but can't be picked:
  only their phone can finish the document.
- **The document** (`InPerson: true`, set only by the server) has the assignee
  as its one signer, with one placeholder and no widgets, and the PDF stored as
  sent (not through `savefile`, which flattens). Your contact for them is
  reused, or made. The server checks the PDF: not password-protected or
  certified, with at least one blank signature field.
- **Signed only in the app.** Browser signing (`signPdf`) and Sign on phone
  refuse it; the signing page shows "open it in the BetterID app" instead. The
  app downloads it, runs its in-person flow and uploads the result
  (`POST /api/v1/documents/:id/signatures`), which completes and seals it,
  appended, so the in-person fields and drawings stay as they are.
- **API:** documents carry `inPerson`; `GET /documents` takes
  `inPerson=true|false`.
- **Code:** server `cloud/parsefunction/inPersonAssign.js` (`inpersonassignees`,
  `inpersonassign`; spec `spec/bsapi-integration/inperson.spec.js`), the
  request email shared with `customRoute/bsapi/notify.js` (`signRequestMail`);
  frontend `src/pages/InPersonFields.jsx`, `src/components/pdf/InPersonNotice.jsx`.
- **The BetterID app** needs a "Documents to sign" list for these
  (BetterSignApps); until then the assignee sees them on the site only. A push
  when a document is assigned comes later (a new relay message type).
- **Fix (same day):** the page called `inpersonassignees`/`inpersonassign`
  with only the `sessiontoken` header, which some of upstream's functions read
  themselves; Parse signs the user in (`request.user`) from
  `X-Parse-Session-Token`, so "Couldn't load the people in your teams". The
  page now sends both.

### 2026-11-25: sign in person from a template

- **"Or start from a template"** on the Sign in person page: a search box over
  the templates the user can see (`getReport`, the Templates report). Picking
  one loads its PDF (`getTemplate`, whose presigned `URL` is fetched straight
  away) and places a box for each of its widgets for signing by hand: a
  signature widget becomes a box named for its role ("Homeowner"), an
  initials widget one named "Homeowner (initials)". A role with several boxes
  gets "Homeowner", "Homeowner 2", ... (one drawing each on the phone). The
  boxes can be moved, renamed, added or removed as for a PDF from disk.
- **Left out:** prefill widgets and every other type (text, date, checkbox,
  ...); the page says how many. Boxes on a page the PDF lacks are dropped
  and counted too. Sizes follow OpenSign's `placeholderWidth`/`Height`,
  including old mobile-view widgets.
- **Read only:** nothing is saved to the template and no document is
  created. `getTemplate` checks access (owner, shared team or colleague).
- **Templates list:** a "Sign in person" item in each template's menu opens
  `/in-person?templateId=<id>`.
- **Code:** `templateBoxes` in `src/utils/inPersonFields.js`;
  `src/pages/InPersonFields.jsx`; the `inperson` action in
  `src/json/ReportJson.js` and `src/reports/template/TemplatesReport.jsx`.
  Strings `in-person.from-template`, `template-*`, `btnLabel.Sign in person`.

### 2026-11-24: prepare a PDF for signing in person

- **New page, "Sign in person"** (`/in-person`, in the sidebar after "Request
  signatures"). Choose a PDF, click on a page wherever someone signs, name the
  box (e.g. "Homeowner"), drag or resize it, and download the PDF. Each box
  becomes a blank, visible signature field (`/FT /Sig`, no `/V`) named for
  the signer, with a `/TU` tooltip ("Signature: Homeowner") and a dashed
  outline showing the name. All in the browser: the PDF is never uploaded and
  no document is created.
- **For the BetterID app's "Sign a PDF in person"** (BetterSignApps #566). The
  phone lists the PDF's blank signature fields by name; for each the owner
  picks Me, In person or Leave blank. Someone without BetterID draws on the
  phone for an In person field, the drawing is stamped into the field's box,
  and the owner's PAdES signature seals the PDF.
- **Field names:** no `.` (it separates field name parts), at most 100
  characters, unique in the PDF (" 2", " 3", ... appended), including the
  top-level names of field groups ("Homeowner" of `Homeowner.phone`); any
  language (text strings).
- **PDFs it refuses:** password-protected, and certified ones (`/Perms
  /DocMDP`), which the phone refuses too. A PDF that already carries a
  signature (a signature field with a `/V`, wherever it's stored, object
  streams included) or usage rights (`/Perms /UR3`, Reader extensions) gets
  the fields as an incremental update, so its signatures stay valid; any other
  is re-saved with a classic cross-reference table.
- **Placement matches pdf.js:** boxes are placed on the crop box clipped to the
  media box, and a `/Rotate` that isn't a multiple of 90 counts as 0. Letting
  go of a dragged or resized box outside it (against the page's edge) doesn't
  place a new box.
- **Code:** `src/utils/inPersonFields.js` (fields, coordinates incl. rotated
  pages), `src/pages/InPersonFields.jsx`, tests next to both.
  `addBlankSignatureField` moved from `phoneSignBase.js` to `appendOnlyPdf.js`
  so the new code doesn't pull in `constant/Utils.js`. Strings `in-person.*`
  and `sidebar.Sign in person` (English; other languages fall back).

### 2026-11-23: the site is Better DocSign

- **Name.** `APP_NAME` / `appName` are "Better DocSign" (was "BetterID"): page
  titles, the manifest (short name "DocSign"), email sender name and subjects, the
  header wordmark, new seal fields (`Better DocSign seal <time>`), and the strings
  that name the site in all seven languages (newsletter, account, integration,
  quota, billing contact, security, Drive, plan benefits, the home page tagline).
  "Open BetterID" in docs and comments is now "Better DocSign".
- **Still BetterID:** everything about the identity: Sign in with BetterID,
  BetterID identities (VLADs), the BetterID phone app, relay and verifier
  messages, "Other apps by BetterID team", and `SignedWith` in audit entries.
- **Copyright stays BetterID.** New `COMPANY_NAME` (frontend) and `companyName`
  (server) are "BetterID". The footer and the email copyright lines use them.
- **Header.** The icon plus "Better DocSign"; the "Sign" pill and ™ are gone.
- **Logos.** The email, sign-in and certificate logos are the icon plus "Better
  DocSign", at the same pixel sizes. File names are unchanged.
- **Message.** "isn't linked to an OpenSign account" now says "a Better DocSign
  account".
- Not renamed: the GitHub repository (`Ixiom-Software/BetterOpenSign`,
  `SOURCE_URL`), and BetterSignApps' "Better OpenSign" (apps and www.betterid.net).

### 2026-11-23: footer copyright is BetterID

- The footer reads `© 2026 BetterID` (`APP_NAME`) instead of
  `© 2021–<year> Cryptid Technologies, Inc.`, and its contact link comes from
  `SUPPORT_EMAIL` (`contact@betterid.net`). OpenSign's own copyright notices and
  `LICENSE` are untouched; "Built on OpenSign" stays.

### 2026-11-23: code, comments, tests and docs say BetterID

- **Renamed:** `bettersignlogin` → `betteridlogin` (cloud function and file),
  `BetterSignSignInButton` → `BetterIDSignInButton`, `markBetterSignSession` /
  `isBetterSignSession` → `markBetterIDSession` / `isBetterIDSession`, the login
  response's `bettersign` flag → `betterid` (frontend and server together), the
  `/api/v1` documents field `signedWithBetterSign` → `signedWithBetterID`,
  placeholder emails `@bettersign.local` → `@betterid.local`, CSS variables
  `--bettersign-*` → `--betterid-*`, and the element `<bettersign-sign-in>` →
  `<betterid-sign-in>` with its `betterid-*` events. Nothing outside this repo used
  them.
- **Button re-vendored** from BetterSignApps `server/signInWithBetterIDButton`
  (commit `cac8260a`) into `vendor/signInWithBetterIDButton/` (frontend and
  server); the old `signInWithBetterSignButton/` copies are gone.
- **Files:** `BetterSignUpdates.md` → `BetterIDUpdates.md`, `docs/BetterSign*.md` →
  `docs/BetterID*.md`, `.github/workflows/bettersign-tests.yml` →
  `betterid-tests.yml`, `bettersign-icon.png` → `betterid-icon.png`,
  `public/bettersign-logo.png` → `public/betterid-logo.png` (`EMAIL_LOGO_URL`). The
  Worker 301s `/bettersign-logo.png` to the new file so emails already sent keep
  their logo.
- **Kept, on purpose:** names other apps sign or send (`vnd.bettersign.*`
  content types, `bettersign-message-v1/v2`, `bettersign-fill/v1/`, the
  extension's `bettersign-extension` / `bettersign-page` messages), the
  `/auth/bettersign/callback` path registered in bs-id, the migration
  `20261114120000-create_bettersign_api_classes` (its name is recorded in the
  database), the BetterSignApps repo name, the Fly app names, and the old-name
  redirect.
- **Database:** the four accounts whose `Company` was "BetterSign" (it fills
  `{{company_name}}` in request and completion emails) now say "BetterID".
  Signed documents keep their recorded `BetterSign` values.

### 2026-11-22: service hosts and contact address move to betterid.net

- **Defaults** name `https://id.betterid.net` (bs-id: `BS_ID_URL` in `fly.toml`,
  `REACT_APP_BS_ID_URL`, the vendored sign-in button), `https://relay.betterid.net`
  (`BS_RELAY_URL`) and `https://verify.betterid.net` (`BS_VERIFIER_URL`).
- **Contact address** is `contact@betterid.net`: `SUPPORT_EMAIL` (frontend and
  server), the footer, the spam-report line in emails, and all seven languages.
- **Not deployed with the rest of the rename.** Deploy once relay, verify and mail
  are live and the browser extension trusts `id.betterid.net`; the checklist and the
  `SMTP_USER_EMAIL` secret change are in DEPLOYMENT.md, "Moving to
  docsign.betterid.net", step 7.
- What still says `bettersign.ing`: the old-name redirect (`redirect.js`, both
  Worker domains), the `opensign.bettersign.ing` alias, and history in this file.

### 2026-11-22: BetterSign is now BetterID; the site moves to docsign.betterid.net

- **What people see says BetterID.** All seven languages, the manifest, the header
  wordmark and its label, "Sign in with BetterID", the server's error messages,
  email subjects and sender name (`appName`), the completion certificate's
  "BetterID identity (VLAD)" label, and new seal fields (`BetterID seal <time>`).
  New audit entries record `SignedWith: 'BetterID'` / `'BetterID phone'`; older
  documents keep `BetterSign`, and nothing reads that value back.
- **Logos.** `public/betterid-logo.png` (emails), `src/assets/images/logo.png`
  (header, sign-in) and the server's `images/logo.png` (completion certificate) are
  the same app icon with "BetterID™" in brand ink. Same pixel sizes as before, so
  nothing that draws them at a fixed size moves. File names are unchanged.
- **Site URL.** Defaults now name `https://docsign.betterid.net`: `BS_API_ORIGIN`
  (the origin desktop, extension and phone statements must name), the email logo,
  and published-certificate links. Both names are bound to the Worker, and its new
  script (`deploy/cloudflare-frontend/redirect.js`, deployed with the committed
  `wrangler.jsonc`) 301s `docsign.bettersign.ing` to the new name, keeping path
  and query. bs-id's `bs-opensign` client accepts both callbacks (BetterSignApps
  PR #498). Moved and deployed 2026-11-22; steps in DEPLOYMENT.md, "Moving to
  docsign.betterid.net".
- **Website links.** The marketing site already serves BetterID at
  `www.betterid.net`, so `WEBSITE_URL`, `TERMS_URL` (`/sign/terms`), the header
  wordmark link, the footer's site and privacy links, and the terms page's site link
  point there.
- **Not renamed, on purpose:** code identifiers and file names (`bs-*`,
  `betteridlogin`, `BetterIDSignInButton`, `<betterid-sign-in>`, the
  `/auth/bettersign/callback` path, `vnd.bettersign.*` content types and
  `bettersign-message-v2`, which the phone and desktop apps sign), database classes,
  this file's name, and the other `bettersign.ing` hosts (`id.`, `relay.`,
  `verify.`, `www.`, `send.`, `contact@`), which move with their own services.
  The vendored sign-in button (`src/vendor/signInWithBetterIDButton/`) has its
  label changed here; BetterSignApps' copy needs the same change.

### 2026-11-17: upstream's Docker Hub workflow is turned off

- The `ci` workflow (`.github/workflows/Docker.yml`, from upstream) failed on every
  push to `staging`. It logs in to Docker Hub with `DOCKERHUB_USERNAME` and
  `DOCKERHUB_TOKEN`, which this repo doesn't have, then pushes to upstream's
  `opensign/opensign` and `opensign/opensignserver` images, which we can't push to.
- It's turned off in GitHub (`gh workflow disable Docker.yml`); the file is
  unchanged. Nothing we deploy uses those images: Fly builds the server from
  `apps/OpenSignServer/Dockerfile`, and the frontend goes out with wrangler.
- When to turn it back on: see [Follow-ups](#follow-ups).

### 2026-11-16: BetterID name and logo instead of OpenSign's

- **Emails.** Subjects, bodies and the sender name say BetterID. The logo is the
  BetterID wordmark from `https://docsign.bettersign.ing/bettersign-logo.png`,
  not OpenSign's image on their CDN. The "report spam" line under every email
  went to `complaints@opensignlabs.com`; it now goes to `contact@bettersign.ing`
  (`SUPPORT_EMAIL` on the server).
- **Web app.** BetterID name, wordmark, favicon and manifest; "BetterID Drive";
  all seven languages. The sidebar's social links (OpenSign's GitHub, LinkedIn, X,
  Discord) are now just our GitHub.
- **Signed PDFs.** The seal's name is BetterID, the field is
  `BetterID seal <time>`, the contact is `contact@bettersign.ing`, and the
  completion certificate carries the BetterID wordmark.
- **AGPL source offer.** The footer now links to this repository's source and its
  AGPL-3.0 license, and still says "Built on OpenSign". "All rights reserved" is
  gone from the copyright line.
- **Terms.** The first-admin sign-up page's "Terms of Service" link goes to
  `https://www.bettersign.ing/sign/terms` (`TERMS_URL`), not OpenSign's terms.
- **No more data to OpenSign Labs.** The first-admin sign-up page offered OpenSign's
  newsletter and posted the admin's name and email to `app.opensignlabs.com`. The
  option is gone and the `newsletter` cloud function does nothing.
- Details: [Branding: name, logo and contacts](#branding-name-logo-and-contacts).

### 2026-11-15: the home page uses the shared Sign in with BetterID button

- **The real drop-in button.** The home page now shows `<betterid-sign-in>`,
  the custom element from BetterSignApps `server/signInWithBetterIDButton`
  (`button.js`, vendored with `browser.js` into
  `apps/OpenSign/src/vendor/signInWithBetterIDButton/`). Our own MUI button
  and its status line are gone.
- **Same server side.** `components/BetterIDSignInButton.jsx` mounts the
  element with hooks that send each step to the existing cloud functions
  (`bsextchallenge`, `bsextlogin`, `bsidlogin`) instead of the kit's
  `/bettersign` routes. `constant/bsid.js` now gives those hooks and this
  site's bs-id settings (`signInButtonOptions()`).
- **The button finishes bs-id's redirect itself.** On
  `/auth/bettersign/callback` it reads the code (checked against `state`) and
  calls `bsidlogin`. `Login.jsx` only takes the session it returns.
- **What users see:** the brand's green pill, a status line under it
  ("Approve on your phone…", denied, refused) and a "Use passkey instead"
  link while the phone is being asked. Errors from the sign-in show under
  the button, not as a toast.
- **Still translated.** The label comes from `home.sign-in-button`. The
  button writes its status and passkey link in English, so
  `BetterIDSignInButton` swaps them (its `texts` prop) for `home.status-*`,
  `home.sign-in-denied` and the new `home.use-passkey-instead` (all seven
  languages). Server errors (refused, not linked) stay as the server words them.

### 2026-11-15: home page in every language; working language dropdown

- **The home page is translated.** The hero text, the three feature lines, the
  Sign in with BetterID button and the signing-link hint now come from
  `home.*` and `signer-link-hint` in all seven languages (en, es, fr, it, de, hi,
  kr). They used to be English whatever language was picked. So are the
  extension sign-in messages ("Approve on your phone…", "Signing in…", "denied
  on your phone"): the vendored button reports them in English and `Login.jsx`
  maps them to `home.status-*` / `home.sign-in-denied`. `Login.test.jsx` reads
  its strings from the English locale file.
- **The language dropdown shows the language in use.** `i18n.js` used
  `whitelist`, an option i18next no longer reads, so a browser set to `de-DE`
  ran as `de-DE` and the dropdown matched no option and showed blank. It now
  uses `supportedLngs` (regional codes resolve to `en`, `de`, …), and
  `SelectLanguage` reads the current language from i18n instead of a copy it
  kept itself. A Korean browser (`ko`) now picks our `kr` translations.
- **The dropdown is labelled.** It has a "Language" label (translated) and a
  globe icon; the profile page keeps its own "Language:" text. "Española" is
  now "Español".
- **`<html lang>` follows the chosen language**, for screen readers and fonts.

### 2026-11-15: "Sign on phone" pushes to the BetterID app

- **No more phone number.** "Sign on phone" sends the field straight to the
  signer's BetterID app, addressed by the VLAD they signed in with. The
  phone-number box and its coordinator Worker (`bs-opensign-sign`,
  `REACT_APP_BS_SIGN_URL`) are gone. Design and protocol:
  [docs/BetterIDPhoneSign.md](docs/BetterIDPhoneSign.md).
- **Only for Sign in with BetterID.** `bsidlogin` now records the session and
  its VLAD in `bs_WebSession`. The button shows only while that session is the
  current one, and the server refuses everyone else. Recipients on the emailed
  link never see it.
- **Delivered over the app's own connection.** The request goes through the
  BetterID relay (`relay.bettersign.ing`): straight to the app if it's open,
  otherwise the relay wakes the phone with FCM. The modal shows which happened.
- **Checked like any VLAD signature.** The app signs a new `bs-docsign-field`
  statement in the canonical bs-message form. It names the document, the field,
  a challenge and the SHA-256 of the image it returns. The verifier checks it
  before the image is applied. Statement, signature and image are kept in
  `bs_PhoneSignRequest`.
- **Only when the user can sign now.** The phone isn't asked for a finished or
  declined document, or when it isn't the user's turn.
- **The request carries no document title.** It isn't encrypted, and anyone who
  claims the user's relay address first would read it; the app looks the title
  up itself. That risk is described in docs/BetterIDPhoneSign.md §8.
- **Stored server-wide values can't split.** `bs_ApiConfig` (the receiver VLAD,
  and now the relay key) gets a unique index on `Key`, so two machines starting
  at once can't end up with different values.
- **New:**
  - cloud functions `bsphonesignstart` and `bsphonesignpoll`;
  - `GET /api/v1/relay-key`, the key docsign signs requests with;
  - settings `BS_RELAY_URL` and `BS_RELAY_SIGNING_KEY` (optional);
  - migration `20261115180000-create_bs_phonesign_classes.cjs`.
- **Needs the BetterID app.** The app doesn't handle these requests yet
  ([docs/BetterIDPhoneSign.md §6](docs/BetterIDPhoneSign.md#6-what-the-betterid-app-needs)).
  Until it does, the button says the app hasn't connected.
- **The Sign on phone button used to send the field key as the document id.**
  It now sends the real document id.

### 2026-11-15: review fixes for VLAD links and user editing

- **Rate limit on desktop sign-in.** `/api/v1/auth/challenge` and `/auth/token`
  allow 30 requests per client IP per minute each (`BS_API_AUTH_RATE_PER_MIN`),
  then answer `429 rate_limited`. They now store a challenge and call the
  verifier for any VLAD, so this keeps anyone from filling `bs_ApiChallenge` or
  loading the verifier through us. Keyed on `Fly-Client-IP`, which the client
  can't set (`cloud/customRoute/bsapi/rateLimit.js`).
- **Sign-in attempts:** a VLAD whose link is turned off now has its attempts
  noted (`LastSeenAt` on its newest row). Two first attempts at once no longer
  leave two rows.
- **`bs_Identity` save hook** sets `Active` to false only on new rows; an update
  that doesn't send `Active` leaves it alone.
- **Users page:** an unassigned identity shows "Unassigned" instead of an empty
  account box.
- **Editing users:** a user can stay in an inactive team but can't be added to
  one.
- **No personal email in source:** the move migration names the built-in link's
  account by the SHA-256 of its email (the repo is public).
- **Tests:** Sign in with BetterID against a mock bs-id (`bsidlogin.spec.js`),
  the rate limit, attempts by turned-off links, simultaneous attempts, org
  admins, user-edit edge cases, and frontend tests for `BsIdentities.jsx` and
  `EditUser.jsx`. Two pending specs describe the known issues below.

### 2026-11-15: admins can edit users

- The Users page has an **Edit** action (pencil) next to Delete. An admin can
  change a user's name, phone, role and teams. **The email can't be changed**:
  it's also the account's username, and documents and contacts find people by it.
- Cloud function `updateuserbyadmin`
  (`apps/OpenSignServer/cloud/parsefunction/updateUserByAdmin.js`), with the same
  rules as `adduser`: admins and org admins only, within their tenant; an org
  admin only within their own organization and not on the tenant admin; roles
  OrgAdmin, Editor or User; teams from the user's organization. The tenant
  admin's role can't be changed, and nobody can change their own role. Name and
  phone are copied to `_User`.
- A role change takes effect for permission checks at once. The user's menus
  follow at their next sign-in.

### 2026-11-15: manage VLAD links on the Users page; unknown VLADs are recorded

- The Users page has a **BetterID identities** section (admins only,
  `apps/OpenSign/src/components/BsIdentities.jsx`). An admin can add a VLAD,
  choose its account, give it a label, switch it on or off, or remove it. It
  shows the links to accounts in the admin's tenant and the unassigned
  identities. Cloud functions `bsidentitylist`, `bsidentitysave` and
  `bsidentitydelete` (`apps/OpenSignServer/cloud/parsefunction/bsIdentityAdmin.js`).
- A VLAD that signs in without an active link is added to `bs_Identity`
  **turned off, with no account**, label `Sign-in attempt`, and `LastSeenAt` set
  (bumped on later attempts). It's still refused. It's only recorded once the
  identity is proven: bs-id's signed `id_token` for Sign in with BetterID, the
  verifier's signature check for the desktop API. So nobody can fill the table by
  posting random VLADs.
- The desktop API now gives an unlinked VLAD a challenge (so its signature can be
  checked), and `/auth/token` answers `403 not_linked`. Before, `/auth/challenge`
  answered `403 not_linked` straight away.
- `bs_Identity` has an `Active` flag (the on/off switch) instead of `RevokedAt`.
  A row is on only if `Active` is `true`, and it must have an account. Migration
  `20261115150000-bs_identity_active_flag.cjs` converts existing rows
  (`Active` = no `RevokedAt`).

### 2026-11-15: VLAD links live only in MongoDB (`bs_Identity`)

- `BS_ID_USERS` is gone. Which account a VLAD signs in to, for both Sign in with
  BetterID and the desktop API, is now read only from the master-key-only
  `bs_Identity` class (`apps/OpenSignServer/utils/bsIdentity.js`).
- Migration `20261115140000-move_bs_id_users_to_bs_identity.cjs` copies the old
  `fly.toml` list (and `BS_ID_USERS`, if a deployment still sets it) into
  `bs_Identity` with the label `Moved from BS_ID_USERS`. VLADs that already have a
  row, and emails with no account, are skipped.
- Linking or unlinking a VLAD no longer needs a redeploy; it takes effect at once.

### 2026-11-15: signed-in users can create documents again

- `DocumentBeforesave` refused every document created with a user's session
  ("VladSignatures is set by the server."), so Request Signatures failed. New
  documents are now checked with `has()`; updates still with `dirty()`.

### 2026-11-15: a wrong verifier secret is reported as such

- When the BetterID verifier refuses this server's `BS_VERIFIER_SECRET`
  (`401 bad_secret`: wrong or not set), the desktop API's sign-in and uploads now
  return `502 verifier_misconfigured` ("This server's BetterID verifier secret
  is wrong or not set") and log an error. They used to return `401
  access_denied`, "The identity's signature didn't verify", which sent people
  looking at the identity instead of the server's settings.

### 2026-11-15: seal completed documents with docsign's BetterID identity

- OpenSign's seal on a completed document, and on its completion certificate,
  can now come from **bs-service-identity**. That's docsign's own BetterID
  identity, a private Fly app (`bs-service-identity`, BetterSignApps
  `server/bs-service-identity`, PR #200). The demo PFX is no longer needed for
  that seal. Plan and reasons: [docs/BsServiceIdentitySealing.md](docs/BsServiceIdentitySealing.md).
- All sealing goes through `apps/OpenSignServer/utils/seal.js`. `SEAL_BACKEND`
  chooses `p12` (the default, today's behaviour) or `bs-service-identity`. A
  tenant that uploaded its own certificate is always sealed with it.
- A seal by the service also produces a `.sig` file, the BetterID proof needed
  to verify it later. It's stored next to the PDF, and the document records how
  it was sealed in two new server-only fields:
  - `Seal` (the signed PDF) and `CertificateSeal` (the certificate):
    `{ backend, recordId, logId, plogVlad, verificationKey, fieldName, sealedLength, sealedAt, sigUrl }`
    for the service, `{ backend: 'p12', tenantCertificate }` for a PFX.
  - `sealedLength`: the `.sig` verifies only the first `sealedLength` bytes of
    the file.
- If the service is down, the last signer's signing fails and nothing is stored.
  They can try again. `SEAL_FALLBACK=p12` seals with the PFX instead (for the
  rollout only); those seals are recorded with `fallback: true`.
- The seal no longer carries a reason, location or contact. bs-sdk writes the
  signature itself and has no fields for them yet. The certificate's name is
  the service's `BS_SERVICE_SIGNER_NAME`, and the field is named
  `OpenSign seal <time>` (`BetterID seal <time>` since 2026-11-16).
- Flattening and sealing a normal (not append-only) document are now two steps:
  `processPdf` only flattens, then the seal is added.

### 2026-11-15: VLAD sign-in signs the canonical bs-message form

- The desktop API (`/api/v1`, [docs/BetterIDAPI.md](docs/BetterIDAPI.md)) now
  requires sign-in and upload statements to be signed as bs-auth signs messages:
  `DOMAIN_SEP ‖ sender_vlad ‖ sender_key_path ‖ receiver_vlad ‖ content_type ‖ body`.
  See [What a VLAD signs to log in](#what-a-vlad-signs-to-log-in).
- A client may send the full signed bytes as `message`; the server inspects them
  and refuses anything not in that form before asking the verifier.
- New setting `BS_API_RECEIVER_VLAD` (this server's VLAD). If it isn't set, the
  server generates a random one on first use and stores it in the master-key-only
  `bs_ApiConfig` class (migration `20261115120000-create_bs_apiconfig.cjs`), so it
  stays the same across machines and restarts. A malformed value turns the desktop
  API's sign-in and uploads off (`503 not_configured`).
- Signatures over the old `SHA-256("bs-login/v1/statement\n" ‖ statement)` digest
  are refused.

### 2026-11-14: BetterID desktop API (`/api/v1`) and append-only signing

- A REST API for the BetterID desktop app, which holds the user's VLAD and keys:
  sign in by signing a challenge (checked by the BetterID verifier), list and
  download documents, and upload a PDF signed on the desktop. Reference:
  [docs/BetterIDAPI.md](docs/BetterIDAPI.md).
- VLAD -> account links moved to the master-key-only `bs_Identity` class
  (`utils/bsIdentity.js`), shared with Sign in with BetterID.
- Once a VLAD has signed a document, it's **append-only**: online signers and
  OpenSign's seal add incremental updates instead of rewriting the PDF, so the
  desktop signature stays valid (`utils/appendOnlyPdf.js` on both server and
  frontend).
- Signing commits are a compare-and-swap on `contracts_Document.SignRevision`, so
  two signers working from the same version can't both be stored.
- Desktop uploads email the next signer for in-order documents, as browser
  signing does.
- Tests: `npm run test:bsapi` and `npm run test:bsapi:integration`
  (`apps/OpenSignServer`), also run in CI (`.github/workflows/betterid-tests.yml`).

### 2026-11-13: sign-in lockdown and one-time code hardening

- **Home page:** Sign in with BetterID is the only way to sign in. The
  email/password form, the "Forgot password?" link and the code sign-in were removed.
  A hint points recipients to the link in their email.
- **Password sign-in blocked on the server** with a `beforeLogin` hook, including
  Parse's `/login` and the `loginuser` function. The Forgot Password and Change
  Password pages, the Change Password menu items and the admin "Reset password"
  action were removed.
- **One-time codes are only for document recipients.** Without a signed-in user, the
  server sends or accepts a code only for an email that is a signer of the given
  document. A signed-in user can only get a code for their own email.
- **Codes are 6 digits** (previously 4), from a secure random generator, valid for
  10 minutes, single use, with a 30-second resend cooldown, 5 wrong attempts per
  code and 10 per email per day.
- **Security fixes:**
  - pending codes were publicly readable through the API
  - codes were stored and logged in plain text
  - `verifyemail` accepted a code sent to any mailbox
  - wrong-attempt counts were reset by requesting a new code
  - recipients' passwords were their email address
- **Account deletion** codes share the same rules and generator.

### 2026-11-06: BetterID brand UI and Sign in with BetterID

- The web app was restyled to the bettersign.ing brand. See [Brand UI](#brand-ui).
- "Sign in with BetterID" through bs-id (OIDC + PKCE) replaced the push-to-phone
  login button. See [Sign in with BetterID](#sign-in-with-betterid).

### 2026-10-09: Material Design 3 web UI

- The web client's DaisyUI/Tailwind components were replaced with Material UI v7
  themed as Material Design 3 (`src/theme/md3Theme.js`, `ThemeModeProvider.jsx`).
  Presentation only; logic unchanged. Playbook: `apps/OpenSign/MD3_MIGRATION.md`.

### 2026-10-07: Cloudflare + Fly.io deployment

- Frontend on Cloudflare Workers Static Assets, Parse Server and MongoDB on Fly.io
  (`deploy/`, `apps/OpenSignServer/Dockerfile`, `fly.toml`). See
  [DEPLOYMENT.md](DEPLOYMENT.md).
- Public file uploads enabled (`FILE_UPLOAD_PUBLIC`) for OpenSign's token-less
  uploads; `Content-Length` exposed cross-origin.
- `patches/parse+8.6.0.patch` fixes parse-js 8.6.0's upload "body stream is locked"
  error (applied by `patch-package` on install).

### 2026-10-06: sign on phone

- "Sign on phone" for a signature field (`src/components/pdf/PhoneSign.jsx`) and the
  `betteridlogin` cloud function, both through the bs-opensign signing Worker. The
  push-to-phone login button was later replaced by bs-id (2026-11-06);
  `betteridlogin` stays for that Worker.

---

## Home page and sign-in

The home page (`apps/OpenSign/src/pages/Login.jsx`) has one way to sign in:
**Sign in with BetterID**. Below it, a hint tells people who were asked to sign a
document to open the link in their email.

There is no email, password or code field on the home page.

All home page text is translated (`home.*` in `public/locales/<lng>/translation.json`).
The language dropdown under the sign-in card switches it straight away and the
choice is remembered in the browser (`i18nextLng`).

### Sign in with BetterID

Sign-in goes through **bs-id** (`https://id.betterid.net`), the BetterID OIDC
provider. The user approves with the passkey on their phone (QR scan, or the same
device), so there is no password to steal.

- The button is the shared `<betterid-sign-in>` element, vendored from
  BetterSignApps (`apps/OpenSign/src/vendor/signInWithBetterIDButton/button.js`)
  and mounted by `src/components/BetterIDSignInButton.jsx` with this site's
  settings and hooks (`apps/OpenSign/src/constant/bsid.js`).
- The browser runs an authorization code + PKCE flow. The button keeps the state,
  nonce and PKCE verifier in `sessionStorage` and redirects to bs-id.
- bs-id returns to `/auth/bettersign/callback`, which shows `Login.jsx` and so the
  button. The button reads the result, removes the code from the address bar, and
  calls the `bsidlogin` cloud function. `Login.jsx` then leaves the callback path
  and finishes signing in with the session.
- `bsidlogin` (`apps/OpenSignServer/cloud/parsefunction/bsidlogin.js`) exchanges the
  code at bs-id `/token`, verifies the ES256 `id_token` against bs-id `/jwks` (`iss`,
  `aud`, `nonce`, `exp`, `iat`) and returns a session for the account that the token's
  `vlad` maps to.
- **Who may sign in:** a VLAD needs an active row in the `bs_Identity` class
  (master key only) pointing at an existing account. Admins manage these on the
  Users page (BetterID identities); an unknown VLAD that signs in shows up there,
  turned off. Or [docs/BetterIDAPI.md §3](docs/BetterIDAPI.md#3-linking-a-vlad-to-an-account). Unknown VLADs
  are refused and logged as `{"event":"bsidlogin_denied","vlad":…}`.
- **No account:** a VLAD with no link, or only its recorded sign-in attempts, is
  refused with error code 4404 (`NO_ACCOUNT_CODE`), and `Login.jsx` sends it to
  `/no-account` (`src/pages/NoAccount.jsx`), which links to the store
  (store.betterid.net) to buy an account.
- **Configuration:** `BS_ID_URL` and `BS_ID_CLIENT_ID` on the server;
  `REACT_APP_BS_ID_URL` and `REACT_APP_BS_ID_CLIENT_ID` at frontend build time.
  Defaults are `https://id.betterid.net` and `bs-opensign`.

### After the first time: a tap on the phone, no QR

If the BetterID browser extension is installed and paired, bs-id's passkey page
offers **Remember this browser** (the `bs-opensign` clients have `extensionLogin`).
That links the extension to this site. From then on, **Sign in with BetterID**
asks the extension first, and the user approves on their phone with one tap
(BetterSignApps `docs/Technical/extension-login-design.md` §4.3):

- The browser half is the shared button vendored from BetterSignApps `server/signInWithBetterIDButton`
  (`apps/OpenSign/src/vendor/signInWithBetterIDButton/button.js` and `browser.js`); `constant/bsid.js`
  gives it this site's settings and points its hooks at the cloud functions below. If
  the extension isn't there, the phone can't help (an older app answers `no-link`
  for a site it has no link to), or the phone doesn't answer, it goes to bs-id's
  passkey page as before ("Use passkey instead" skips the wait). Since 2026-12-02
  no link is needed first: the phone approves a first sign-in to the site itself.
- `bsextchallenge` issues a single-use challenge (`bs_LoginChallenge`, master key
  only, 3 minutes). The phone signs a bs-login statement naming this origin
  (`BS_API_ORIGIN`), the bs-id client (`BS_ID_CLIENT_ID`) and that challenge.
- `bsextlogin` (`cloud/parsefunction/bsextlogin.js`) uses up the challenge, checks the
  statement with the vendored `apps/OpenSignServer/vendor/signInWithBetterIDButton/server.js` and the
  signature through the verifier, then signs in the account the VLAD maps to, exactly
  as `bsidlogin` does (same `bs_Identity` rules, same BetterID session).
- Both functions are limited per IP (`BS_API_AUTH_RATE_PER_MIN`), using Fly's
  `Fly-Client-IP`. Hosting off Fly behind a proxy needs `PARSE_SERVER_TRUST_PROXY`,
  or every client shares one limit: see DEPLOYMENT.md item 14, "Rate limit off Fly".
- bs-id's redirect back is only used when its `state` matches the sign-in this tab
  started (the button's `takePasskeyCallback`). A crafted `?error=`/`?code=` link
  is ignored: the page shows the button as usual and a pending sign-in is left alone.
- Tests: `spec/bsapi-integration/bsextlogin.spec.js` (server),
  `src/constant/bsid.test.js` and `src/pages/Login.test.jsx` (frontend, `npm test`
  in `apps/OpenSign`).
- To update the vendored copies, run BetterSignApps
  `server/signInWithBetterIDButton/scripts/vendor.mjs` (see its README): the
  `button` set into `apps/OpenSign/src/vendor/signInWithBetterIDButton`, the
  `server` set into `apps/OpenSignServer/vendor/signInWithBetterIDButton`.
  `--check` reports copies that have fallen behind.

- This replaced the earlier push-to-phone "Log in with BetterID" button
  (`BetterIDLogin.jsx`, removed). The `betteridlogin` cloud function stays for the
  BetterID Worker, and `bsidlogin` reuses its `/loginAs` helper.

### What a VLAD signs to log in

**Any login where a VLAD signs something signs the canonical bs-message form**,
the same bytes bs-auth signs (BetterSignApps `crates/bs-message/src/message.rs`
`build_tbs`):

```
"bettersign-message-v2" ‖ sender_vlad ‖ Varbytes(sender_key_path)
‖ receiver_vlad ‖ Varbytes(content_type) ‖ Varbytes(body)
```

`sender_vlad` is the identity signing in, `sender_key_path` is `/keys/primary`,
`receiver_vlad` is the site's VLAD (`BS_API_RECEIVER_VLAD`, generated and stored
if unset), `content_type` says
what the body is (`application/vnd.bettersign.login+cbor` for sign-in) and `body`
is the sign-in statement (origin, `rp`, challenge, time). `Varbytes` is an unsigned
LEB128 length then the bytes. The signature covers these bytes directly.

The desktop API checks this today (`apps/OpenSignServer/cloud/customRoute/bsapi/statement.js`,
`inspectSignedMessage`); new VLAD sign-in paths should reuse it rather than sign a
statement or digest
directly. Website sign-in through bs-id is unaffected: bs-id checks the passkey and
OpenSign checks bs-id's `id_token`.

### Recipients: the emailed signing link

Only a signed-in BetterID user can send a document. The people they send it to
(recipients) don't sign in on the home page. They open the signing link from their
email (`/login/<link>`, `GuestLogin.jsx`), which takes them straight to that document.

- The link carries the document and the recipient's email, so the recipient never
  types their email. The page shows it, locked.
- If the sender turned on the email-code check for the document (`IsEnableOTP`), the
  recipient must first enter the 6-digit code emailed to them. Without it, the link
  alone opens the document.
- The server only sends or accepts that code when the email is a signer of that
  document. See [One-time codes](#one-time-codes-otc).

### No username/password sign-in

Password sign-in is turned off everywhere, not just hidden:

- **Server:** a `Parse.Cloud.beforeLogin` hook (`apps/OpenSignServer/cloud/main.js`)
  rejects every password sign-in: Parse's `/login` REST endpoint and the `loginuser`
  cloud function. BetterID and the recipient code still work, because they get
  their sessions from `/loginAs`, which doesn't run that hook. Sign-up
  (`usersignup`, `addadmin`) is also unaffected.
- **Why it matters:** when a contact or recipient gets an account, upstream OpenSign
  sets the password to the email address (`savecontact.js`, `editContact.js`,
  `ContactBookAftersave.js`, `linkContactToDoc.js`). With `/login` open, anyone who
  knew a recipient's email could sign in as them.
- **Frontend:** the email/password form, the Forgot Password and Change Password
  pages (`/forgetpassword`, `/changepassword`), the Change Password entries in the
  header menu and the profile page, and the admin "Reset password" action on the
  Users list are removed.
- Anything outside this app that signs in with a password through the API (scripts,
  a mobile app) stops working.

### Brand UI

The web app is restyled to match the bettersign.ing sites (BetterSignApps
`website/brand/brand.css`):

- Theme (`apps/OpenSign/src/theme/md3Theme.js`): the brand palette (ink, green, teal),
  a system font stack with heavy headings, pill gradient buttons, 16px soft cards and
  brand table headers. Dark mode uses the same ink palette. The `bs` tokens are
  exported for components.
- A dark ink top bar with the BetterID wordmark and product pill (`BrandMark`), a
  light sidebar with green active pills, and a dark brand footer.
- The login page sits on the brand hero band (`BrandHero.jsx`), with the "Sign
  documents with an identity you hold." pitch beside the sign-in card.
- DaisyUI themes, global CSS, `theme-color` and the web manifest use the same brand
  palette.

### Branding: name, logo and contacts

OpenSign is AGPL-3.0. The license covers the code, not the OpenSign name or logo
(§7(e) lets the authors keep their trademarks), and a changed version has to be
marked as changed (§5(a)). So this deployment calls itself Better DocSign (a BetterID product) and credits
OpenSign. What we keep: OpenSign's copyright notices and `LICENSE`, "Built on
OpenSign" in the footer, and a link to our source for everyone who uses the
hosted app (§13).

- **One place for the name.** Frontend: `apps/OpenSign/src/constant/brand.js`
  (`APP_NAME` = Better DocSign, `COMPANY_NAME` = BetterID for copyright lines,
  `SUPPORT_EMAIL`, `WEBSITE_URL`, `TERMS_URL`, `EMAIL_LOGO_URL`, `SOURCE_URL`,
  `UPSTREAM_URL`). Upstream hard-codes `"OpenSign™"` in about 30
  files; ours import `APP_NAME` instead. Server: `appName`, `companyName`, `supportEmail`
  (`SUPPORT_EMAIL`), `emailLogoUrl` (`EMAIL_LOGO_URL`) and `spamReportMsg` in
  `apps/OpenSignServer/Utils.js`; the email templates in `files/` already use
  `{{appName}}`.
- **Logos.** `src/assets/images/logo.png` (header, sign-in), `public/betterid-logo.png`
  (emails; the frontend must be deployed for the image to load),
  `public/logo192.png`, `logo512.png` (manifest), the favicon in
  `src/constant/appinfo.js`, and `apps/OpenSignServer/images/logo.png`
  (completion certificate). The wordmark is the BetterID app icon plus "Better DocSign"
  in brand ink (`#0f2b3d`).
- **Translations.** Values in every `public/locales/*/translation.json` say
  BetterID and `contact@betterid.net`. Keys keep upstream's names
  (`sidebar.OpenSign™ Drive`, `subscribe-to-opensign`) so upstream merges line up.
- **Left as OpenSign, on purpose:** links to OpenSign's help docs
  (`docs.opensignlabs.com`, still the right docs), the fonts on
  `cdn.opensignlabs.com`, the SSO default in `auth/authadapter.js`, and
  `public/openapi.json` (upstream's API description).

---

## One-time codes (OTC)

Every emailed code follows the rules first built for account deletion. They live in
`apps/OpenSignServer/cloud/parsefunction/emailOtp.js`:

| Rule | Value |
|---|---|
| Length | 6 digits (`OTP_LENGTH`), previously 4 |
| Generator | `crypto.randomInt`, previously `Math.random()` |
| Expiry | 10 minutes (`OTP_EXPIRES_MIN`) |
| Resend cooldown | 30 seconds (`RESEND_COOLDOWN_SEC`) |
| Wrong attempts per code | 5, then a new code is needed (`MAX_ATTEMPTS`) |
| Wrong attempts per day | 10 per email in 24 hours, even across resends (`MAX_DAILY_FAILS`) |
| Use | Single use: the code is removed once verified |
| Storage | Only an HMAC-SHA256 of the code (keyed with the master key), never the code |
| Comparison | Constant time (`crypto.timingSafeEqual`) |

Where the codes are used:

| Flow | Who can get a code | Send | Verify |
|---|---|---|---|
| Recipient opening a document from the signing link (`GuestLogin.jsx`) | A signer of that document (`docId` required) | `SendOTPMailV1` | `AuthLoginAsMail` |
| Signed-in user verifying their email before signing (`IsEnableOTP`) | Only the user's own email | `SendOTPMailV1` | `verifyemail` |
| Account deletion (`customRoute/deleteAccount`) | The account's admin email | `POST /delete-account/:userId/otp` | `POST /delete-account/:userId` |

Codes are never a way to sign in from the home page. Without a signed-in user, the
server refuses to send or accept a code unless the email is a signer of the given
document (`assertDocRecipient`). This stops someone using the code flow to get into
a BetterID user's account.

Why 6 digits and not 9: the recipient's email is already part of the code check (a
code only works for the email it was sent to), and the per-code and per-day caps limit
an attacker to 10 guesses a day out of 1,000,000. Moving to 9 digits only makes sense
if those caps are removed.

Other changes:

- **`defaultdata_Otp` is master-key only.** This class was created on the fly with
  public permissions, so anyone with the app ID could read pending codes. Migration
  `20261113000000-lock_defaultdata_otp.cjs` locks it down and removes the old
  plaintext codes. Each row now holds `Email`, `CodeHash`, `ExpiresAt`, `SentAt`,
  `Tries`, `FailsSince` and `DailyFails`.
- **`verifyemail` only verifies the signed-in user's own email.** It used to accept
  any email address as a parameter. A user could then verify their account with a code
  sent to a different mailbox.
- **The code is no longer written to the server log.**
- **Errors are real errors.** Wrong, expired or rate-limited codes return a
  `Parse.Error` with a readable message, and the UI shows it. Previously the functions
  returned strings such as `"Invalid Otp"`. If sending the email fails, the request
  now fails instead of storing a code nobody received.
- **The account deletion flow** shares the same constants and generator, and compares
  codes in constant time. It keeps its own storage on `contracts_Users`.
- **Frontend:** code inputs accept exactly 6 digits, with `inputmode="numeric"` and
  `autocomplete="one-time-code"` for autofill on phones.
  `runPublicCloudFn` (`apps/OpenSign/src/constant/Utils.js`) calls these functions
  without a session (the recipient page) and shows the server's message on failure.
  `handleSendOTP`, used by signed-in users, now sends the session so the server
  knows whose email to use. "Code sent" is only shown when sending succeeded.

---

## API changes

These matter to anything that calls the Parse API directly. The app itself is
already updated.

| Endpoint | Before | Now |
|---|---|---|
| `POST /login`, `loginuser` | Signed in with email and password | Always refused: "Password sign-in is disabled. Sign in with BetterID." |
| `SendOTPMailV1` | Sent a 4-digit code to any email; returned `"Otp send"` | Without a session: needs `docId`, and `email` must be a signer of it. With a session: always sends to the signed-in user's email and ignores `email`. Returns `{ cooldownSec, expiresInMin }`. Errors during the cooldown. |
| `AuthLoginAsMail` | `{ email, otp }`; returned `"Invalid Otp"` or `"user not found!"` as results | Needs `{ email, otp, docId }`; `email` must be a signer of `docId`. Wrong, expired or locked codes return an error. |
| `verifyemail` | `{ email, otp }`; checked the code against `email` | `{ otp }`; the code is checked against the signed-in user's email. `email` is ignored. |
| `defaultdata_Otp` class | Readable and writable with the app ID | Master key only |

Added by this fork (none of these exist upstream):

| Endpoint or class | What it is |
|---|---|
| `/api/v1/*` (REST) | Desktop API; see [docs/BetterIDAPI.md](docs/BetterIDAPI.md) |
| `bsidlogin` | Sign in with BetterID: exchanges a bs-id code for a session |
| `betteridlogin` | Session for an identity verified by the BetterID Worker |
| `bsidentitylist`, `bsidentitysave`, `bsidentitydelete` | Users page: manage VLAD links (admins) |
| `updateuserbyadmin` | Users page: edit a user's name, phone, role, teams (admins) |
| `bs_Identity`, `bs_ApiChallenge`, `bs_ApiToken`, `bs_ApiConfig` classes | Master key only. VLAD links, sign-in challenges, API tokens, generated settings |
| `contracts_Document` fields `VladSignatures`, `SignRevision`, `Seal`, `CertificateSeal` | Writable only with the master key |

---

## Deploying the sign-in lockdown (2026-11-13)

Later changes list their own deploy steps in their PRs and in the change log.


1. **Deploy the API** (`fly deploy` for `docsign-bettersign-api`, see
   [DEPLOYMENT.md](DEPLOYMENT.md)). Migrations run when the server starts, which
   applies `20261113000000-lock_defaultdata_otp.cjs`.
2. **Deploy the frontend.** Deploy it together with the API: the old home page signs
   in with a password, which the new API refuses.
3. **Codes requested before the deploy stop working.** Recipients just request a new
   one.
4. **Check after deploying:**
   - Sign in with BetterID works.
   - A password sign-in is refused, for example:
     `curl -X POST <API>/login -H 'X-Parse-Application-Id: <appId>' -d '{"username":"<email>","password":"<email>"}'`
     should fail with "Password sign-in is disabled".
   - Reading the codes class with only the app ID is refused:
     `curl <API>/classes/defaultdata_Otp -H 'X-Parse-Application-Id: <appId>'`
   - A recipient can open a document that requires the email code, using the
     6-digit code from their email.
   - `fly logs` shows no `OTP sent <code>` lines.

---

## Testing the sign-in lockdown (2026-11-13)

The desktop API, sealing, VLAD links and user editing have automated tests:
`npm run test:bsapi` and `npm run test:bsapi:integration` in `apps/OpenSignServer`.


Done:

- The frontend production build passes.
- All changed server files pass a syntax check.
- The code rules were checked against a fake in-memory database:
  - 6 digits
  - only a hash stored
  - resend cooldown
  - lockout after 5 wrong attempts
  - daily cap across resends, which resets after 24 hours
  - single use
  - expiry
  - the recipient check: signer via `Placeholders` or `Signers`, case-insensitive;
    unknown documents and non-signers refused
- The new home page was checked in a browser (screenshot).
- The installed Parse Server source was checked: `beforeLogin` runs for password
  sign-in and third-party `authData` sign-in (not used here), but not for `/loginAs`
  or sign-up.

Not yet done; needs a running API and real email:

- A recipient opening a document end to end with the emailed code.
- Signed-in email verification before signing.
- The `beforeLogin` block against a live server.
- The migration against the real database.

---

## Changes from upstream OpenSign

This section lists every file this fork changes, so that merging a newer
upstream OpenSign shows where conflicts can happen and what has to survive them.
Keep it current: any PR that touches an upstream file adds or updates its row.

- **Fork point:** upstream commit `e5f2c5c0a`. Upstream remotes: `upstream`
  (OpenSignLabs/OpenSign) next to `origin` (Ixiom-Software/BetterOpenSign).
- **Upstream since then** (as of 2026-11-15): `upstream/main` is 26 commits
  ahead of the fork point, `upstream/staging` 20.
- **Regenerate the raw list:**

  ```sh
  git fetch upstream
  git diff --name-status $(git merge-base HEAD upstream/main) HEAD   # A added, M modified, D deleted
  git log --oneline --no-merges $(git merge-base HEAD upstream/main)..HEAD -- <file>   # why a file changed
  ```

### Upstream files we modified (conflict risk)

Server (`apps/OpenSignServer/`):

| File | What we changed | Since |
|---|---|---|
| `index.js` | Public file uploads (`FILE_UPLOAD_PUBLIC`), `Content-Length` exposed cross-origin | 2026-10-07 |
| `cloud/main.js` | Registers our cloud functions (`betteridlogin`, `bsidlogin`, `bsidentity*`, `updateuserbyadmin`, `bsphonesign*`, `inpersonassign*`, `mailinbox*`, `bslicense*`, `getorganizations`) and the `bs_Identity` and `contracts_Users` save hooks; `beforeLogin` hook blocking password sign-in ("Sign in with BetterID") | 2026-10-06 → 12-02 |
| `cloud/customRoute/customApp.js` | Mounts the desktop API router (`bsapi`) at `/api/v1`, and `POST /inbound/mail` (`inboundMail.js`) | 2026-11-14 → 11-25 |
| `cloud/parsefunction/pdf/PDF.js` | Append-only signing once a VLAD signed; signing commits as a compare-and-swap on `SignRevision`; the seal goes through `utils/seal.js`; email logo is `emailLogoUrl`; `signPdf` refuses `InPerson` documents | 2026-11-14 → 11-25 |
| `Utils.js` | `saveFileUsage` takes the tenant to count against (emailed PDFs, 2026-11-25); `appName` is Better DocSign (BetterSign, then BetterID, until 2026-11-23); adds `companyName` (BetterID, for copyright lines), `supportEmail` (default `contact@betterid.net`), `emailLogoUrl` (default `docsign.betterid.net`), `spamReportMsg`; `mailTemplate` logo | 2026-11-16 → 11-22 |
| `cloud/parsefunction/sendMailv3.js`, `sendMailWithAttachment.js`, `sendSystemMail.js` | Spam-report footer from `spamReportMsg` (to `supportEmail`, not `complaints@opensignlabs.com`) | 2026-11-16 |
| `cloud/parsefunction/declinedocument.js`, `ForwardDoc.js` | Email logo is `emailLogoUrl` | 2026-11-16 |
| `cloud/parsefunction/Newsletter.js` | Does nothing (upstream posts to `app.opensignlabs.com`) | 2026-11-16 |
| `cloud/customRoute/docxtopdf.js` | Error messages name `supportEmail` | 2026-11-16 |
| `images/logo.png` | Better DocSign wordmark (completion certificate) | 2026-11-16 → 11-23 |
| `cloud/parsefunction/pdf/GenerateCertificate.js` | Completion certificate lists the PDF's digital signatures and their VLADs ("BetterID identity (VLAD)") | 2026-11-17 → 11-22 |
| `cloud/parsefunction/pdf/Placeholder.js` | Signature placeholder keeps indirect AcroForm `/Fields` and `/SigFlags` (needed for incremental updates) | 2026-11-14 |
| `cloud/parsefunction/DocumentBeforesave.js` | `VladSignatures`, `SignRevision`, `Seal`, `CertificateSeal`, `PhoneSignLock*`, `InPerson` writable only with the master key (creates checked with `has()`) | 2026-11-14 → 11-25 |
| `cloud/parsefunction/generateCertificatebydocId.js` | Certificate sealed through `utils/seal.js` | 2026-11-15 |
| `cloud/parsefunction/SendMailOTPv1.js`, `AuthLoginAsMail.js`, `VerifyEmail.js` | Rewritten on `emailOtp.js` (recipient-only, hashed 6-digit codes) | 2026-11-13 |
| `cloud/customRoute/deleteAccount/deleteUtils.js`, `deleteUser.js` | Share `emailOtp.js` constants; constant-time code comparison; `deleteUser` also deletes the user's emailed-PDF addresses (`deleteMailInboxes`, step 4b) | 2026-11-13 → 11-25 |
| `cloud/parsefunction/sendDeleteUserMail.js`, `cloud/customRoute/deleteAccount/deleteUtils.js` | Copyright line names `companyName` (BetterID), not the app | 2026-11-23 |
| `package.json`, `package-lock.json` | `@cantoo/pdf-lib`, `mailparser`, `mailauth`; test scripts `test:bsapi`, `test:bsapi:integration` | 2026-11-14 → 11-25 |
| `cloud/parsefunction/getUserListByOrg.js` | Another organization's users: the tenant Admin only (upstream: any OrgAdmin in the tenant) | 2026-12-02 |
| `cloud/parsefunction/getTeams.js` | `organizationId` param: another organization's teams for the tenant Admin; no crash for a caller without an organization | 2026-12-02 |
| `cloud/parsefunction/addUser.js` | Saves the `contracts_Users` row with the master key (`contractsUsersBeforeSave.js`) | 2026-12-02 |
| `cloud/parsefunction/resetPassword.js` | An OrgAdmin only in their own organization | 2026-12-02 |
| `cloud/parsefunction/updateTenant.js` | The tenant Admin only (upstream: OrgAdmins too) | 2026-12-02 |
| `.env.example` (repo root) | Seal settings (`SEAL_BACKEND`, `BS_SERVICE_IDENTITY_*`); emailed-PDF settings (`BS_INBOUND_MAIL_*`); team seat licenses (`BS_LICENSE_*`, `LICENSE_*`) | 2026-11-15 → 11-27 |

Frontend (`apps/OpenSign/`). Almost every file under `src/` was also restyled
by the Material Design 3 migration (2026-10-09, 129 files, presentation only:
DaisyUI/Tailwind markup replaced with MUI v7, logic untouched; rules in
`MD3_MIGRATION.md`). Expect markup conflicts in any upstream UI change; take
upstream's logic and keep our MUI markup. The files below also have behaviour
changes:

| File | What we changed | Since |
|---|---|---|
| `src/pages/Login.jsx` | BetterID-only sign-in card (bs-id) with the shared `<betterid-sign-in>` button; password form, code form and "additional info" modal removed; marks a Sign in with BetterID session (`bsSession`) for Sign on phone; hero text translated (`home.*`); a "no account" refusal (code 4404) goes to `/no-account` | 2026-10-06 → 11-26 |
| `src/i18n.js` | `supportedLngs` instead of the removed `whitelist`; `ko` → `kr`; sets `<html lang>` | 2026-11-15 |
| `src/components/pdf/SelectLanguage.jsx` | Value read from i18n (no local copy); "Language" label and globe icon; "Español" spelling | 2026-11-15 |
| `src/pages/GuestLogin.jsx` | 6-digit code input; sends `docId`; shows server errors | 2026-11-13 |
| `src/pages/UserList.jsx` | Reset-password action removed; Edit user action; BetterID identities section; Team seats section; organization picker for the tenant Admin | 2026-11-13 → 12-02 |
| `src/components/AddUser.jsx` | `organization` prop: adds to the organization the Users page shows (its teams from `getteams`) | 2026-12-02 |
| `src/json/ReportJson.js` | `usersActions`: reset password removed, Edit added; Templates row menu: "Sign in person" (action `inperson`) | 2026-11-13 → 11-25 |
| `src/pages/UserProfile.jsx` | Change Password button removed; "code sent" only on success; "Email PDFs to Better DocSign" card (`MailInboxCard`) under the profile | 2026-11-13 → 11-25 |
| `src/pages/SignyourselfPdf.jsx`, `src/components/pdf/VerifyEmail.jsx` | 6-digit codes; "code sent" only on success; `SignyourselfPdf` passes the document id to Sign on phone | 2026-11-13 → 11-15 |
| `src/pages/PdfRequestFiles.jsx` | Append-only signing for documents a VLAD signed; passes the document id to Sign on phone; an `InPerson` document shows `InPersonNotice` instead of the signing page | 2026-11-14 → 11-25 |
| `src/components/pdf/WidgetsValueModal.jsx` | "Sign on phone" (PhoneSign), only for a Sign in with BetterID session on a saved document | 2026-10-06 → 11-15 |
| `src/constant/Utils.js` | `runPublicCloudFn`; `handleSendOTP` sends the session; keeps signature fields when flattening an append-only PDF; app name, email logo and support address from `brand.js` | 2026-11-13 → 11-16 |
| Files that hard-coded `"OpenSign™"`: `src/components/Title.jsx`, `bulksend/BulkSendUi.jsx`, `pdf/EditTemplate.jsx`, `preferences/MailTemplateEditor.jsx`, `shared/fields/FolderModal.jsx`, `shared/fields/SelectFolder.jsx`, `emailbuilder/getConfiguration/sample/{request,completion}-email.ts`, `src/pages/Form.jsx`, `Opensigndrive.jsx`, `Preferences.jsx`, `UpdateExistUserAdmin.jsx`, `src/primitives/DownloadPdfZip.jsx`, `RenderReportCell.jsx`, `src/reports/document/DocumentsReport.jsx`, `src/reports/template/TemplatesReport.jsx` (also `Login.jsx`, `GuestLogin.jsx`, `SignyourselfPdf.jsx`, `PdfRequestFiles.jsx` and the brand files above) | Import `APP_NAME` from `src/constant/brand.js`; the email samples use `EMAIL_LOGO_URL`. On merge, any new `"OpenSign™"` from upstream becomes `APP_NAME` | 2026-11-16 |
| `src/pages/AddAdmin.jsx` | Terms link is `TERMS_URL` (betterid.net/sign/terms); OpenSign newsletter opt-in removed |  2026-11-16 → 11-22 |
| `src/components/pdf/AgreementContent.jsx` | Site link is www.betterid.net; support address is `SUPPORT_EMAIL` (contact@betterid.net) | 2026-11-16 → 11-22 |
| `src/components/SocialMedia.jsx` | Only a GitHub link, to this repository | 2026-11-16 |
| `src/constant/appinfo.js`, `src/assets/images/logo.png` | App-icon favicon; Better DocSign wordmark | 2026-11-16 → 11-23 |
| `src/App.jsx` | `/auth/bettersign/callback` route; `/forgetpassword`, `/changepassword` removed; `/in-person` route; `/no-account` route | 2026-11-06 → 11-26 |
| `src/json/menuJson.js` | "Sign in person" sidebar item (`/in-person`) | 2026-11-24 |
| `src/reports/template/TemplatesReport.jsx` | `inperson` action opens `/in-person?templateId=` (also in the `APP_NAME` row below) | 2026-11-25 |
| `src/components/Header.jsx`, `Footer.jsx`, `FullScreenButton.jsx`, `ThemeToggle.jsx`, `sidebar/Menu.jsx`, `Sidebar.jsx`, `SubMenu.jsx`, `src/layout/HomeLayout.jsx` | BetterID brand (ink top bar, wordmark, green pills, brand footer); Change Password menu item removed; footer links our source and AGPL-3.0 license, "Built on OpenSign", copyright `© 2026 BetterID` | 2026-11-06 → 11-23 |
| `src/index.css`, `src/styles/dark-theme-improvements.css`, `tailwind.config.js`, `index.html`, `public/manifest.json` | Brand colours and DaisyUI themes, theme-color; manifest name Better DocSign (short name DocSign) | 2026-11-06 → 11-22 |
| `public/locales/en/translation.json` | `signer-link-hint`, `bs-identities.*`, edit-user strings, `phone-sign.*`, `in-person.*`, `sidebar.Sign in person`, `btnLabel.Sign in person`, `mail-inbox.*`, `team-seats.*`, `users-organization`, `users-license-team`, `users-org-inactive` (the last four also in the other languages; the rest English only, other languages fall back); `home.*`; `no-account.*` | 2026-11-13 → 12-02 |
| `public/locales/{es,fr,it,de,hi,kr}/translation.json` | `signer-link-hint`, `home.*` (home page), `no-account.*` (the no-account page), `team-seats.*`, `users-organization`, `users-license-team`, `users-org-inactive`, appended at the end | 2026-11-15 → 12-02 |
| `public/locales/*/translation.json` (all seven) | Values name the site Better DocSign and the identity BetterID (BetterSign until 2026-11-22) instead of OpenSign / OpenSign™, and `contact@betterid.net` (`contact@bettersign.ing` until 2026-11-22) instead of `*@opensignlabs.com`; keys unchanged | 2026-11-16 → 11-22 |
| `package.json`, `package-lock.json` | MUI v7, `@cantoo/pdf-lib`, `patch-package` postinstall | 2026-10-07 → 11-14 |

Repo root: `README.md` (link to this file), `.gitignore`.

Not changed but turned off: `.github/workflows/Docker.yml` is disabled in GitHub
(2026-11-17). Upstream changes to it merge cleanly and it stays off; see
[Follow-ups](#follow-ups) before turning it back on.

### Upstream files we deleted

`apps/OpenSign/src/pages/ForgetPassword.jsx`, `src/pages/ChangePassword.jsx`,
`src/primitives/PasswordResetModal.jsx` (no password sign-in). If upstream
changes them, drop the change; if upstream adds new imports of them, remove those.

### Files only this fork has (no conflicts expected)

- **Desktop API:** `apps/OpenSignServer/cloud/customRoute/bsapi/*`,
  `utils/bsIdentity.js`, `utils/appendOnlyPdf.js`, docs `docs/BetterIDAPI.md`.
- **Sign on phone:** `cloud/parsefunction/bsPhoneSign.js`, `utils/bsWebSession.js`,
  the relay client `cloud/customRoute/bsapi/relay.js`, docs
  `docs/BetterIDPhoneSign.md`.
- **Sealing:** `apps/OpenSignServer/utils/seal.js`, `docs/BsServiceIdentitySealing.md`.
- **Sign in person, assigned:** `cloud/parsefunction/inPersonAssign.js`,
  `spec/bsapi-integration/inperson.spec.js`.
- **Emailed PDFs:** `cloud/customRoute/inboundMail.js`,
  `cloud/parsefunction/mailInbox.js`, `spec/bsapi-integration/inboundmail.spec.js`,
  `spec/bsapi/inboundWorker.spec.js`, the Email Worker `deploy/cloudflare-inbound-mail/`.
- **Sign-in and admin cloud functions:** `cloud/parsefunction/bsidlogin.js`,
  `betteridlogin.js`, `emailOtp.js`, `bsIdentityAdmin.js`, `updateUserByAdmin.js`,
  `getOrganizations.js`, `contractsUsersBeforeSave.js`.
- **Frontend:** `src/theme/md3Theme.js`, `src/theme/ThemeModeProvider.jsx`,
  `src/constant/bsid.js` (+ test), `src/components/BetterIDSignInButton.jsx`,
  `src/vendor/signInWithBetterIDButton/*` (vendored), `src/components/BrandHero.jsx`, `BsIdentities.jsx`,
  `EditUser.jsx` (both with `*.test.jsx`), `pdf/PhoneSign.jsx` (+ test), `src/utils/appendOnlyPdf.js` (+ test),
  `src/utils/phoneSignBase.js` (+ test), in-person signing `src/pages/InPersonFields.jsx` and
  `src/utils/inPersonFields.js` (both + test), `src/components/pdf/InPersonNotice.jsx`, `src/components/MailInboxCard.jsx` (+ test), `src/pages/UserProfile.test.jsx`,
  the no-account page `src/pages/NoAccount.jsx` (+ test),
  `src/assets/images/betterid-icon.png`, `src/constant/brand.js`,
  `public/betterid-logo.png`, `public/logo192.png`, `public/logo512.png`,
  `patches/parse+8.6.0.patch`,
  `MD3_MIGRATION.md`.
- **Tests and CI:** `apps/OpenSignServer/spec/bsapi/*`, `spec/bsapi-integration/*`,
  `spec/support/bsapi*.json`, `.github/workflows/betterid-tests.yml`.
- **Deployment:** `deploy/*`, `apps/OpenSignServer/Dockerfile`,
  `apps/OpenSignServer/fly.toml`, `DEPLOYMENT.md`.
- **Database migrations** (`apps/OpenSignServer/databases/migrations/`, run in
  this order on startup; keep their timestamps after upstream's):
  `20261113000000-lock_defaultdata_otp`, `20261114120000-create_bettersign_api_classes`,
  `20261115120000-create_bs_apiconfig`, `20261115140000-move_bs_id_users_to_bs_identity`,
  `20261115150000-bs_identity_active_flag`, `20261115180000-create_bs_phonesign_classes`,
  `20261116120000-create_bs_phonesignpdf_classes`, `20261117120000-create_bs_publishedcert`,
  `20261125120000-create_bs_mail_inbox`.
  Shared helpers live next to them in `databases/migrationUtils.cjs` (not in
  `migrations/`, where `parse-dbtool` would run them).

### Upgrading to a newer upstream

1. Branch from `staging`, `git merge upstream/main` (merge, don't rebase: the
   fork's history is shared).
2. Resolve conflicts with the tables above: keep upstream's fixes, re-apply our
   behaviour. The riskiest files are `pdf/PDF.js` (signing and sealing),
   `cloud/main.js` (registrations and the `beforeLogin` block), `Login.jsx` and
   anything upstream adds that signs in with a password or sends one-time codes.
3. Check new upstream migrations don't undo ours (class permissions on
   `defaultdata_Otp`, `bs_*` classes, `contracts_Document` fields).
4. Check new upstream routes or cloud functions don't reopen password sign-in or
   send codes to arbitrary emails.
5. Run `npm run test:bsapi` and `npm run test:bsapi:integration`
   (`apps/OpenSignServer`), and the frontend `vite build` and `vitest run`.
6. Update this section: new fork point, and any rows that changed.

---

## Follow-ups

Known issues, found in review on 2026-11-15 (two fixed 2026-12-02: an org
admin signing in as the tenant admin, and users changing their own role):

- **Unassigned sign-in attempts are shared by every tenant.** Any tenant's admin
  sees them and can link one to an account in their tenant, so its owner would
  sign into that tenant. Harmless while docsign has one tenant. Fix: show unassigned
  rows only to `contracts_Admin`, or record which site the attempt came from.
  Pending spec: "doesn't show another tenant's admins the unassigned sign-in attempts".
- **An admin's link isn't proof that the VLAD agreed (BetterSignApps#648).**
  `bsidentitysave` (Users page) links any VLAD that has no active link to an
  account the Admin or OrgAdmin can see, and the link works at once; its owner
  never confirms it. VLADs are on completion certificates. Everything that reads
  links (`accountForVlad`: `bsidlogin`, `bsextlogin`, the desktop API and the
  BetterID app's document list, `bsIdSessionVlad`; and `inpersonassign`'s
  "linked") then treats that VLAD as the account's user: its next sign-in lands
  in the admin's account, and with self sign-up or seat provisioning on it never
  gets its own. A link the admin then turns off also blocks it. That sign-in
  also gives the admin a BetterID session of the captured VLAD (a user can read
  their account's session tokens), which passes `bsIdSessionVlad`: the admin
  can act as that VLAD in Team seats and Sign on phone (BetterSignApps#834). So
  nothing may treat a link as proof that the account's user holds the VLAD
  (Team seats did until 2026-12-04), and until this is fixed neither is a
  session on that account. Harmless while only the operator's admins can link; keep
  `BS_SELF_SIGNUP` and `BS_LICENSE_PROVISIONING` off until it's fixed. The only
  other links are made by self sign-up and seat provisioning, in the request in
  which the VLAD proved itself, so they're fine. Recommended fix: a link an
  admin makes, or points at another account, is pending (`Pending: true`;
  today's links stay as they are). `accountForVlad` ignores pending rows, so they
  don't sign anyone in and don't block self sign-up; and since a pending link
  never signs the VLAD in to the admin's account, it also closes the
  session-token path above. When the VLAD signs in
  through bs-id, `bsidlogin` answers a new code with the organization and the
  account's email, and the page asks "Join <organization> as <email>?": Join
  makes the link active; Not me unassigns it and the sign-in goes on as if it
  weren't there. The extension's 4201 falls through to bs-id, where it's asked;
  the desktop API refuses a pending link ("sign in on the website once").
  Rejected: matching the account's email to the VLAD's verified email (an admin
  can make an account with anyone's email, and the extension and desktop API
  carry none); stopping self-signed-up admins and OrgAdmins from linking (closes
  it for strangers, but removes "add a colleague's VLAD" and still lets a
  hand-made tenant's admin capture a VLAD). Good as a stopgap if self sign-up
  must go on first.
- **Sign-in is refused for a moment after deploying the `Active` flag.** Migrations
  run in the background after the server starts taking requests (`index.js`). Until
  `20261115150000-bs_identity_active_flag` has run, existing `bs_Identity` rows have
  no `Active` and count as off: linked VLADs are refused and live desktop tokens
  stop. If the migration fails partway, the remaining rows stay off. After that
  deploy, check `fly logs` for `Migrated 20261115150000` and sign in once. Longer
  term, run migrations before the server listens.
- **`createdocumentfromapp` trusts what it's given (upstream, security).** It
  stores the `CreatedBy`, `ExtUserPtr` and `Signers` the client sends, with the
  master key, without checking they're the caller's. `inpersonassign` doesn't
  use it; a check that `CreatedBy` is the caller and the signers are the
  caller's contacts would close it for everything else.

- **Team seats: removing a seat doesn't turn off the account here** unless
  `BS_LICENSE_REQUIRED` is on (see the change log). With the gate on, team
  members can't use the extension sign-in or the desktop app until those
  paths can present a license.

Other follow-ups:

- **New team members can't sign in until they're linked.** Adding a user creates the
  account, but they can only sign in once an admin links their BetterID VLAD on the
  Users page. Their first sign-in attempt puts the VLAD there, turned off.
- **Admins can't change a user's email.** It's also the username, and documents
  and contacts find people by it; changing it needs those updated together.
- **The Add User form still shows a generated password** (`AddUser.jsx`). It can no
  longer be used and could be removed. The same goes for the password on the
  first-run admin setup page (`AddAdmin.jsx`).
- **Upstream still gives contacts their email as a password.** It's harmless while
  the `beforeLogin` hook is in place. Setting a random password in those four places
  would keep it safe if the hook were ever removed.
- **The email-code check is optional per document** (`IsEnableOTP`). Without it, the
  signing link alone opens the document. Turning it on by default for documents sent
  from this fork would make every recipient confirm their email.
- **`resetpassword` and `loginuser`** are still registered on the server. They no
  longer do anything useful and could be removed.
- **`npm run lint` doesn't run in either app.** ESLint 9 ignores the
  `.eslintrc.json` files (upstream's), the repo-root config needs
  `eslint-plugin-react` in the server, and the frontend config needs
  `eslint-plugin-react-hooks`, which isn't installed. Until the configs move to
  `eslint.config.js`, lint the server with
  `ESLINT_USE_FLAT_CONFIG=false npx eslint --no-eslintrc -c .eslintrc.json --env jasmine <files>`
  (in `apps/OpenSignServer`). Use the same flags for the frontend with
  `--resolve-plugins-relative-to .`, a copy of its config without
  `react-hooks`, and `--rule react/react-in-jsx-scope:off` (the app uses the
  automatic JSX runtime).
- **Docker images of BetterID aren't published.** Upstream's `ci` workflow
  (`.github/workflows/Docker.yml`) is turned off in GitHub, since it pushes to
  upstream's Docker Hub images. The repo-root `docker-compose.yml` still pulls
  those images, so it runs plain OpenSign, not BetterID. Turn the workflow back
  on once we want BetterID images, e.g. to offer one-command self-hosting or to
  deploy from a prebuilt image instead of building on Fly. First:
  - point `matrix.image` at our own registry, e.g. `ghcr.io/ixiom-software/…`
    (GitHub's registry: log in with `GITHUB_TOKEN` and add `packages: write`, so
    no new secrets), or add Docker Hub secrets for our own account;
  - check `apps/OpenSign/Dockerhubfile` and `apps/OpenSignServer/Dockerhubfile`
    build BetterID as we deploy it (Fly uses `apps/OpenSignServer/Dockerfile`);
  - point `docker-compose.yml` at the new images;
  - then `gh workflow enable Docker.yml --repo Ixiom-Software/BetterOpenSign`.
- **The new `signer-link-hint` text is English only.** Other languages fall back to
  English.
- **"Sign on phone" needs the BetterID app to handle it.** The app has to
  register with the relay for the identity and handle `docsign-sign-request`
  ([docs/BetterIDPhoneSign.md §6](docs/BetterIDPhoneSign.md#6-what-the-betterid-app-needs)).
  Other gaps are listed in §8 of that doc:
  - an approval isn't yet a VLAD entry in the audit trail;
  - the request isn't sealed;
  - someone can claim a user's relay address before their phone does, then read
    their request ids and block Sign on phone for them (needs a relay change);
  - sessions from before the deploy need a new sign-in.
- **The extension sign-in's signature isn't the canonical form yet.** The phone signs
  the bare digest `SHA-256("bs-login/v1/statement\n" ‖ statement)`, as it does for
  oauthService, not the canonical bs-message form
  ([What a VLAD signs to log in](#what-a-vlad-signs-to-log-in)). The check lives in
  one place (BetterSignApps `server/signInWithBetterIDButton`, vendored here), so moving to the
  canonical form is a change to the phone and that package, then a re-vendor.
