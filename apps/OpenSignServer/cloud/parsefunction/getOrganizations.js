// Users page: the organizations in the caller's tenant, so the tenant Admin
// can pick one and see its users (getuserlistbyorg). Each license team gets
// its own organization in the hosted site's tenant (utils/bsLicenseAccounts.js).
// The tenant Admin only: an OrgAdmin sees just their own organization.
//
// Returns [{ objectId, name, isActive, licenseTeam (bool), own (bool) }],
// the caller's own first, then by name.

const forbidden = () => new Parse.Error(Parse.Error.OPERATION_FORBIDDEN, 'Unauthorized.');

export default async function getOrganizations(request) {
  if (!request.user) {
    throw new Parse.Error(Parse.Error.INVALID_SESSION_TOKEN, 'User is not authenticated.');
  }
  const caller = await new Parse.Query('contracts_Users')
    .equalTo('UserId', { __type: 'Pointer', className: '_User', objectId: request.user.id })
    .notEqualTo('IsDisabled', true)
    .first({ useMasterKey: true });
  const tenantId = caller?.get('TenantId')?.id;
  if (!caller || caller.get('UserRole') !== 'contracts_Admin' || !tenantId) throw forbidden();

  const tenantPtr = { __type: 'Pointer', className: 'partners_Tenant', objectId: tenantId };
  const orgs = await new Parse.Query('contracts_Organizations')
    .equalTo('TenantId', tenantPtr)
    .findAll({ useMasterKey: true });
  const teamRows = await new Parse.Query('bs_LicenseTeam')
    .equalTo('TenantId', tenantPtr)
    .findAll({ useMasterKey: true });
  const licensed = new Set(teamRows.map(r => r.get('OrganizationId')?.id).filter(Boolean));
  const ownId = caller.get('OrganizationId')?.id;
  return orgs
    .map(o => ({
      objectId: o.id,
      name: o.get('Name') || '',
      isActive: o.get('IsActive') !== false,
      licenseTeam: licensed.has(o.id),
      own: o.id === ownId,
    }))
    .sort((a, b) => (a.own === b.own ? a.name.localeCompare(b.name) : a.own ? -1 : 1));
}
