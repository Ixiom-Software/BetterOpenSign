// contracts_Users: who someone is here (role, tenant, organization, teams, and
// the _User the row belongs to) changes only with the master key, so through
// the cloud functions that check the caller (adduser, updateuserbyadmin, ...).
// A user's own row is writable with their session (its ACL), and the pages
// save it for the profile and tours; without this, a user could make
// themselves contracts_Admin, or join another organization or team, through
// the REST API. License teams' members share the hosted site's tenant, so
// that would reach every team.

const LOCKED = ['UserRole', 'TenantId', 'OrganizationId', 'TeamIds', 'UserId'];

// Pointers (as Parse objects or JSON) and arrays of them, by id.
const norm = v =>
  Array.isArray(v) ? v.map(norm) : v && typeof v === 'object' ? (v.id ?? v.objectId ?? v) : v;
const same = (a, b) => JSON.stringify(norm(a)) === JSON.stringify(norm(b));

export default function contractsUsersBeforeSave(request) {
  if (request.master) return;
  const obj = request.object;
  const original = request.original;
  const changed = LOCKED.filter(
    k => obj.dirty(k) && !(original && same(obj.get(k), original.get(k)))
  );
  if (changed.length) {
    throw new Parse.Error(
      Parse.Error.OPERATION_FORBIDDEN,
      `${changed.join(', ')} can only be changed by an admin.`
    );
  }
}
