const UPSTREAM = 'https://dav.jianguoyun.com/dav/';
const FILE_NAME = 'home-ledger.json.enc';
const MAX_BODY_BYTES = 5 * 1024 * 1024;

const CORS_HEADERS = {
  'access-control-allow-origin': '*',
  'access-control-allow-methods': 'GET, PUT, OPTIONS',
  'access-control-allow-headers': 'Authorization, Content-Type',
  'access-control-max-age': '86400',
  'vary': 'Origin',
};

export default {
  async fetch(request, env) {
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    const url = new URL(request.url);
    if (url.pathname !== '/' || !['GET', 'PUT'].includes(request.method)) {
      return errorResponse(404, 'Not found');
    }
    if (!env.SYNC_TOKEN || !env.NUTSTORE_USERNAME || !env.NUTSTORE_PASSWORD) {
      return errorResponse(500, 'Worker 环境变量尚未配置完整');
    }
    if (request.headers.get('authorization') !== `Bearer ${env.SYNC_TOKEN}`) {
      return errorResponse(401, '同步访问令牌不正确');
    }

    const folder = parseFolder(url.searchParams.get('folder') || '家账');
    if (!folder) return errorResponse(400, '备份目录不合法');

    if (request.method === 'PUT') {
      const length = Number(request.headers.get('content-length') || 0);
      if (length > MAX_BODY_BYTES) return errorResponse(413, '备份文件过大');
    }

    const username = env.NUTSTORE_USERNAME.trim();
    const password = env.NUTSTORE_PASSWORD.trim();
    const auth = `Basic ${base64(`${username}:${password}`)}`;
    const fileUrl = `${folder.url}${encodeURIComponent(FILE_NAME)}`;

    if (request.method === 'GET') {
      let upstream = await fetch(fileUrl, {
        headers: { authorization: auth },
      });
      // 目录尚未创建时部分 WebDAV 服务返回 403/409：建目录后重试一次。
      if (upstream.status === 403 || upstream.status === 409) {
        const created = await ensureFolders(folder, auth);
        if (created) return created;
        upstream = await fetch(fileUrl, { headers: { authorization: auth } });
      }
      return relay(upstream);
    }

    const body = await request.arrayBuffer();
    if (body.byteLength > MAX_BODY_BYTES) return errorResponse(413, '备份文件过大');

    let upstream = await fetch(fileUrl, {
      method: 'PUT',
      headers: {
        authorization: auth,
        'content-type': 'application/octet-stream',
      },
      body,
    });

    if (upstream.status === 403 || upstream.status === 409) {
      const created = await ensureFolders(folder, auth);
      if (created) return created;
      upstream = await fetch(fileUrl, {
        method: 'PUT',
        headers: {
          authorization: auth,
          'content-type': 'application/octet-stream',
        },
        body,
      });
    }

    return relay(upstream);
  },
};

async function ensureFolders(folder, auth) {
  for (const directoryUrl of folder.parents) {
    const created = await fetch(directoryUrl, {
      method: 'MKCOL',
      headers: { authorization: auth },
    });
    await created.arrayBuffer();
    if (created.status === 401) {
      return errorResponse(401, '坚果云账号或应用密码不正确（HTTP 401）');
    }
    if (!created.ok && created.status !== 405) {
      return errorResponse(502, `坚果云建目录失败：HTTP ${created.status}`);
    }
  }
  return null;
}

function parseFolder(raw) {
  const parts = raw.trim().split('/').map((part) => part.trim()).filter(Boolean);
  if (parts.length === 0 || parts.length > 5) return null;
  if (parts.some((part) => part === '.' || part === '..' || part.includes('\\'))) {
    return null;
  }

  let current = UPSTREAM;
  const parents = [];
  for (const part of parts) {
    current += `${encodeURIComponent(part)}/`;
    parents.push(current);
  }
  return { url: current, parents };
}

async function relay(upstream) {
  const body = await upstream.arrayBuffer();
  if (!upstream.ok && upstream.status !== 404) {
    let message;
    if (upstream.status === 401) {
      message = '坚果云账号或应用密码不正确（HTTP 401）';
    } else if (upstream.status === 403) {
      message = '坚果云拒绝访问该路径（HTTP 403），请确认备份目录可写';
    } else {
      message = `坚果云返回 HTTP ${upstream.status}`;
    }
    return errorResponse(upstream.status, message);
  }
  return new Response(body.byteLength === 0 ? null : body, {
    status: upstream.status,
    headers: {
      ...CORS_HEADERS,
      'content-type': 'application/octet-stream',
      'cache-control': 'no-store',
    },
  });
}

function errorResponse(status, message) {
  return new Response(JSON.stringify({ error: message }), {
    status,
    headers: { ...CORS_HEADERS, 'content-type': 'application/json; charset=utf-8' },
  });
}

function base64(text) {
  const bytes = new TextEncoder().encode(text);
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary);
}
