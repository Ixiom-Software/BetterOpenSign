export default async function getTeams(request) {
  const activeTeams = request.params.active;
  const organizationId = request.params.organizationId;
  if (!request?.user) {
    throw new Parse.Error(Parse.Error.INVALID_SESSION_TOKEN, 'User is not authenticated.');
  }
  try {
    const extUserQuery = new Parse.Query('contracts_Users');
    extUserQuery.equalTo('UserId', {
      __type: 'Pointer',
      className: '_User',
      objectId: request.user.id,
    });
    extUserQuery.notEqualTo('IsDisabled', true);
    const resExt = await extUserQuery.first({ useMasterKey: true });
    const extUser = JSON.parse(JSON.stringify(resExt));
    // Another organization's teams (organizationId): the tenant Admin only,
    // for an organization in their tenant (the Users page's organization list).
    let orgId = extUser?.OrganizationId?.objectId;
    if (organizationId && organizationId !== orgId) {
      const org = await new Parse.Query('contracts_Organizations')
        .get(organizationId, { useMasterKey: true })
        .catch(() => null);
      if (
        extUser?.UserRole !== 'contracts_Admin' ||
        !extUser.TenantId?.objectId ||
        org?.get('TenantId')?.id !== extUser.TenantId.objectId
      ) {
        throw new Parse.Error(Parse.Error.OPERATION_FORBIDDEN, 'Unauthorized.');
      }
      orgId = organizationId;
    }
    const teamCls = new Parse.Query('contracts_Teams');
    teamCls.equalTo('OrganizationId', {
      __type: 'Pointer',
      className: 'contracts_Organizations',
      objectId: orgId,
    });
    if (activeTeams) {
      teamCls.equalTo('IsActive', true);
    }
    teamCls.descending('createdAt');
    const teamRes = await teamCls.find({ useMasterKey: true });
    if (teamRes && teamRes.length > 0) {
      return teamRes;
    } else {
      return [];
    }
  } catch (err) {
    console.log('err in getTeams', err);
    const code = err?.code || 400;
    const msg = err?.message || 'Something went wrong.';
    throw new Parse.Error(code, msg);
  }
}
