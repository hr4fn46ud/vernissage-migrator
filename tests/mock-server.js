// Minimal Vernissage API for integration.sh. The rules follow the source code of
// VernissageServer 1.46: which fields an endpoint reads, resets or requires.
const http = require('http');

const state = {
  profile: { id: '1', userName: 'target', account: 'target@example.test', name: 'Old', bio: 'Old bio',
    locale: 'de_DE', emailWasConfirmed: true, manuallyApprovesFollowers: true,
    includePublicPostsInSearchEngines: true, includeProfilePageInSearchEngines: false,
    fields: [{ id: '5', key: 'Web', value: 'https://example.test' }] },
  attachments: {}, statuses: [], uploads: [], registered: [], tokenValid: true, tooFrequent: 1,
};
let nextId = 100;
let base = '';

const image = Buffer.from('fake image');
const users = Array.from({ length: 45 }, (_, i) => ({ relation: String(1000 - i), user: { id: String(i * 7 + 3), userName: `u${i}` } }));
const posts = [
  { id: '12', note: 'three', visibility: 'public', createdAt: '2026-01-03T00:00:00Z', attachments: [{}] },
  { id: '11', note: 'two', visibility: 'followers', createdAt: '2026-01-02T00:00:00Z', attachments: [{}] },
  { id: '10', note: 'one', visibility: 'public', sensitive: true, contentWarning: 'heights', category: { id: '77', name: 'Street' },
    createdAt: '2026-01-01T00:00:00Z', attachments: [{
      description: '@Tower; "tall"', blurhash: 'LKO2', license: { id: '900', name: 'Attribution', code: 'CC BY' },
      location: { id: '901', name: 'Köln & Umland', latitude: '50.9', longitude: '6.9', country: { code: 'DE', name: 'Germany' } },
      metadata: { exif: { make: 'Fuji', film: 'Velvia', flash: 'Off', latitude: '50.9N', focalLength: '23' } } }] },
];

http.createServer((req, res) => {
  const chunks = [];
  req.on('data', c => chunks.push(c));
  req.on('end', () => {
    const body = Buffer.concat(chunks).toString('latin1');
    const url = new URL(req.url, base);
    const path = url.pathname.replace('/api/v1', '');
    const token = (req.headers.authorization || '').replace('Bearer ', '');
    const send = (code, data) => { res.writeHead(code, { 'Content-Type': 'application/json' }); res.end(JSON.stringify(data ?? {})); };
    const json = () => JSON.parse(Buffer.concat(chunks).toString('utf8'));
    const page = (items, idOf, dataOf) => {
      const max = url.searchParams.get('maxId');
      const rows = items.filter(i => !max || BigInt(idOf(i)) < BigInt(max)).slice(0, Number(url.searchParams.get('limit')));
      return { maxId: rows.length ? idOf(rows[rows.length - 1]) : undefined, data: rows.map(dataOf) };
    };

    if (path === '/_state') return send(200, state);
    if (path === '/_set') { Object.assign(state, json()); return send(200); }
    if (path.startsWith('/photo')) { res.writeHead(200); return res.end(image); }
    if (path === '/account/login') return send(state.loginCode || 400, { code: state.loginError || 'invalidLoginCredentials' });
    if (path === '/register') { state.registered.push(json()); return send(201); }
    if (token && !state.tokenValid) return send(401, { code: 'unauthorized' });

    if (state.failPath && path === state.failPath) return send(state.failCode);

    const own = name => token === `token-${name}`;
    if (req.method === 'GET' && path === '/users/source')
      return send(200, { id: '2', userName: 'source', account: 'source@example.test', name: 'Neu', bio: 'New #old', ...(own('source') && { emailWasConfirmed: true }) });
    if (path === '/users/source/statuses')
      return send(200, page(posts, p => p.id, p => ({ ...p, attachments: p.attachments.map(a => ({ ...a, originalFile: { url: `${base}/photo/${p.id}.jpeg?x=1.2/3` } })) })));
    if (path === '/users/source/following' || path === '/users/source/followers')
      return send(200, page(users, u => u.relation, u => u.user));
    if (path === '/users/target') {
      if (req.method === 'GET') return send(200, own('target') ? state.profile : { ...state.profile, emailWasConfirmed: undefined });
      const dto = json();
      Object.assign(state.profile, { name: dto.name, bio: dto.bio, fields: dto.fields || [],
        manuallyApprovesFollowers: dto.manuallyApprovesFollowers || false,
        includePublicPostsInSearchEngines: dto.includePublicPostsInSearchEngines || false,
        includeProfilePageInSearchEngines: dto.includeProfilePageInSearchEngines || false });
      return send(200, state.profile);
    }
    if (!own('target')) return send(path.startsWith('/users/') ? 404 : 401);
    if (path === '/licenses') return send(200, { data: [{ id: '31', name: 'All Rights Reserved', code: '' }, { id: '32', name: 'Attribution', code: 'CC BY' }] });
    if (path === '/categories/all') return send(200, [{ id: '41', name: 'Street' }]);
    if (path === '/locations')
      return send(200, url.searchParams.get('code') === 'DE' && url.searchParams.get('query') === 'Köln & Umland'
        ? [{ id: '50', name: 'Köln & Umland', latitude: '1', longitude: '1' }, { id: '51', name: 'Köln & Umland', latitude: '50.9', longitude: '6.9' }] : []);
    if (req.method === 'POST' && path === '/attachments') {
      const id = String(nextId++);
      state.uploads.push([...body.matchAll(/; name="([^"]+)"/g)].map(m => m[1]));
      state.attachments[id] = {};
      return send(201, { id, url: `${base}/${id}.jpg`, previewUrl: `${base}/${id}s.jpg` });
    }
    const match = path.match(/^\/attachments\/(\d+)$/);
    if (req.method === 'PUT' && match) {
      const dto = json();
      if (!dto.url || !dto.previewUrl) return send(400, { code: 'incorrectRequestFormat' });
      if (state.rejectMetadata) return send(500);
      state.attachments[match[1]] = dto;
      return send(200);
    }
    if (req.method === 'POST' && path === '/statuses') {
      if (state.tooFrequent-- > 0) return send(429, { code: 'statusCreationTooFrequent', parameters: { waitSeconds: '0.4' } });
      const dto = json();
      dto.id = String(nextId++);
      state.statuses.push(dto);
      if (state.expireAfterPost) state.tokenValid = false;
      return send(201, dto);
    }
    return send(404, { code: 'notFound' });
  });
}).listen(0, '127.0.0.1', function () {
  base = `http://127.0.0.1:${this.address().port}`;
  console.log(base);
});
