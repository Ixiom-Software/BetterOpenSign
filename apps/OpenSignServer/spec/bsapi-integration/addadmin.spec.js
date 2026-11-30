// The first admin (cloud/parsefunction/AddAdmin.js): once there is one,
// addadmin makes nobody else an admin, whatever the page shows.
import { MASTER, PARSE, PUBLIC, mkMember, mkTenant, req, tag } from './support/lib.js';

describe('addadmin', () => {
  beforeAll(async () => {
    await mkMember(await mkTenant(), 'contracts_Admin');
  });

  it('is refused when an admin exists, and creates no account', async () => {
    const email = `intruder-${tag()}@example.com`;
    const r = await req('POST', `${PARSE}/functions/addadmin`, {
      headers: PUBLIC,
      body: {
        userDetails: {
          name: 'Intruder',
          email,
          password: 'x-' + tag(),
          company: 'Elsewhere',
          role: 'contracts_Admin',
        },
      },
    });
    expect(r.status).toBe(400);
    expect(r.json.code).toBe(119);
    expect(r.json.result).toBeUndefined();

    const where = encodeURIComponent(JSON.stringify({ username: email }));
    const users = await req('GET', `${PARSE}/users?where=${where}`, { headers: MASTER });
    expect(users.json.results).toEqual([]);
  });
});
