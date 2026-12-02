// An OrgAdmin's reach: their own organization only. License teams'
// organizations share the hosted site's tenant (utils/bsLicenseAccounts.js),
// and each team's admin is an OrgAdmin, so nothing an OrgAdmin can do may
// touch another organization or the tenant Admin. The tenant Admin sees every
// organization in the tenant (getorganizations, getuserlistbyorg, getteams).
import { MASTER, PARSE, identity, mkMember, mkTenant, ptr, req } from './support/lib.js';

const mk = async (className, body) =>
  (await req('POST', `${PARSE}/classes/${className}`, { headers: MASTER, body })).json.objectId;
const get = async (className, id) =>
  (await req('GET', `${PARSE}/classes/${className}/${id}`, { headers: MASTER })).json;
const call = (who, fn, body = {}) =>
  req('POST', `${PARSE}/functions/${fn}`, { headers: who.session, body });

describe("An OrgAdmin's reach", () => {
  let tenant;
  let org;
  let teamOrg;
  let orgTeam;
  let teamOrgTeam;
  let admin;
  let teamAdmin;
  let teamMember;
  let orgUser;
  let outsider;

  beforeAll(async () => {
    tenant = await mkTenant();
    org = await mk('contracts_Organizations', {
      Name: 'Site',
      TenantId: ptr('partners_Tenant', tenant),
    });
    teamOrg = await mk('contracts_Organizations', {
      Name: 'Seats Inc',
      TenantId: ptr('partners_Tenant', tenant),
    });
    const team = orgId =>
      mk('contracts_Teams', {
        Name: 'All Users',
        IsActive: true,
        OrganizationId: ptr('contracts_Organizations', orgId),
      });
    orgTeam = await team(org);
    teamOrgTeam = await team(teamOrg);
    await mk('bs_LicenseTeam', {
      LicenseTeam: `scope${Date.now()}`,
      Name: 'Seats Inc',
      TenantId: ptr('partners_Tenant', tenant),
      OrganizationId: ptr('contracts_Organizations', teamOrg),
      TeamId: ptr('contracts_Teams', teamOrgTeam),
    });
    const inOrg = (orgId, teamId) => ({
      OrganizationId: ptr('contracts_Organizations', orgId),
      TeamIds: [ptr('contracts_Teams', teamId)],
    });
    admin = await mkMember(tenant, 'contracts_Admin', inOrg(org, orgTeam));
    orgUser = await mkMember(tenant, 'contracts_User', inOrg(org, orgTeam));
    teamAdmin = await mkMember(tenant, 'contracts_OrgAdmin', inOrg(teamOrg, teamOrgTeam));
    teamMember = await mkMember(tenant, 'contracts_User', inOrg(teamOrg, teamOrgTeam));
    outsider = await mkMember(await mkTenant(), 'contracts_Admin');
  });

  describe('BetterID identities', () => {
    it("lists only the OrgAdmin's organization's accounts, never the tenant Admin", async () => {
      const r = await call(teamAdmin, 'bsidentitylist');
      expect(r.status).toBe(200);
      expect(r.json.result.accounts.map(a => a.userId).sort()).toEqual(
        [teamAdmin.userId, teamMember.userId].sort()
      );
      const all = await call(admin, 'bsidentitylist');
      expect(all.json.result.accounts.map(a => a.userId)).toEqual(
        jasmine.arrayContaining([admin.userId, orgUser.userId, teamAdmin.userId])
      );
    });

    it("can't link a VLAD to the tenant Admin or another organization's account", async () => {
      for (const target of [admin, orgUser]) {
        const r = await call(teamAdmin, 'bsidentitysave', {
          vlad: identity().vlad,
          userId: target.userId,
          active: true,
        });
        expect(r.status).toBe(400);
        expect(r.json.code).toBe(119);
      }
      const own = await call(teamAdmin, 'bsidentitysave', {
        vlad: identity().vlad,
        userId: teamMember.userId,
      });
      expect(own.status).toBe(200);
    });
  });

  describe('the Users page', () => {
    it("lists another organization's users for the tenant Admin only", async () => {
      const mine = await call(teamAdmin, 'getuserlistbyorg', { organizationId: teamOrg });
      expect(mine.status).toBe(200);
      expect(mine.json.result.map(u => u.objectId).sort()).toEqual(
        [teamAdmin.extId, teamMember.extId].sort()
      );
      const theirs = await call(teamAdmin, 'getuserlistbyorg', { organizationId: org });
      expect(theirs.json.code).toBe(119);

      const r = await call(admin, 'getuserlistbyorg', { organizationId: teamOrg });
      expect(r.status).toBe(200);
      expect(r.json.result.length).toBe(2);
      const outside = await call(outsider, 'getuserlistbyorg', { organizationId: teamOrg });
      expect(outside.status).not.toBe(200);
    });

    it("lists the tenant's organizations for the tenant Admin, own first", async () => {
      const r = await call(admin, 'getorganizations');
      expect(r.status).toBe(200);
      expect(r.json.result).toEqual([
        { objectId: org, name: 'Site', isActive: true, licenseTeam: false, own: true },
        { objectId: teamOrg, name: 'Seats Inc', isActive: true, licenseTeam: true, own: false },
      ]);
      for (const who of [teamAdmin, teamMember]) {
        expect((await call(who, 'getorganizations')).json.code).toBe(119);
      }
    });

    it("gives the tenant Admin another organization's teams, no one else", async () => {
      const own = await call(teamAdmin, 'getteams', { active: true });
      expect(own.json.result.map(t => t.objectId)).toEqual([teamOrgTeam]);
      const r = await call(admin, 'getteams', { active: true, organizationId: teamOrg });
      expect(r.json.result.map(t => t.objectId)).toEqual([teamOrgTeam]);
      expect((await call(teamAdmin, 'getteams', { organizationId: org })).json.code).toBe(119);
      expect((await call(outsider, 'getteams', { organizationId: teamOrg })).json.code).toBe(119);
    });

    it("lets the tenant Admin add a user to a team's organization", async () => {
      const r = await call(admin, 'adduser', {
        name: 'Added',
        email: `added-${Date.now()}@example.com`,
        password: 'unused-password-1',
        organization: { objectId: teamOrg, company: 'Seats Inc' },
        team: teamOrgTeam,
        tenantId: tenant,
        role: 'User',
      });
      expect(r.status).toBe(200);
      expect(r.json.result.OrganizationId.objectId).toBe(teamOrg);
    });
  });

  it("can't reset another organization's passwords", async () => {
    const r = await call(teamAdmin, 'resetpassword', {
      userId: orgUser.userId,
      password: 'another-password-1',
    });
    expect(r.json.code).toBe(101); // OBJECT_NOT_FOUND
    const own = await call(teamAdmin, 'resetpassword', {
      userId: teamMember.userId,
      password: 'another-password-1',
    });
    expect(own.status).toBe(200);
  });

  it("nobody changes their own role, organization or teams without an admin's cloud function", async () => {
    const me = await mkMember(tenant, 'contracts_User', {
      OrganizationId: ptr('contracts_Organizations', teamOrg),
      TeamIds: [ptr('contracts_Teams', teamOrgTeam)],
    });
    const put = body =>
      req('PUT', `${PARSE}/classes/contracts_Users/${me.extId}`, {
        headers: me.session,
        body,
      });
    for (const body of [
      { UserRole: 'contracts_Admin' },
      { OrganizationId: ptr('contracts_Organizations', org) },
      { TeamIds: [ptr('contracts_Teams', orgTeam)] },
      { TenantId: ptr('partners_Tenant', tenant), UserRole: 'contracts_OrgAdmin' },
      { UserId: ptr('_User', admin.userId) },
    ]) {
      const r = await put(body);
      expect(r.status).toBe(400);
      expect(r.json.code).toBe(119);
    }
    const row = await get('contracts_Users', me.extId);
    expect(row.UserRole).toBe('contracts_User');
    expect(row.OrganizationId.objectId).toBe(teamOrg);

    // The profile and tours still save, and so does a page resending the same values.
    expect((await put({ Name: 'Renamed', TourStatus: [{ loginTour: true }] })).status).toBe(200);
    expect((await put({ UserRole: 'contracts_User', TeamIds: row.TeamIds })).status).toBe(200);
    const made = await req('POST', `${PARSE}/classes/contracts_Users`, {
      headers: me.session,
      body: {
        UserId: ptr('_User', me.userId),
        UserRole: 'contracts_Admin',
        TenantId: ptr('partners_Tenant', tenant),
      },
    });
    expect(made.status).not.toBe(201);
  });

  it("can't change the tenant's email templates", async () => {
    const details = { RequestSubject: 'Sign this now' };
    const r = await call(teamAdmin, 'updatetenant', { tenantId: tenant, details });
    expect(r.json.code).toBe(119);
    expect((await get('partners_Tenant', tenant)).RequestSubject).toBeUndefined();
    expect((await call(admin, 'updatetenant', { tenantId: tenant, details })).status).toBe(200);
  });
});
