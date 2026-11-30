const previewOrigin = 'https://tongyeok-talk-lab-20261024--android2010-oqe1xgt8.web.app';
const roles = ['korean', 'mongolian'];

export async function previewQaAccess({method, origin, authorization, target, config, verify, issue}) {
  const error = (status, code) => ({status, body: {error: code}});
  if (method !== 'POST') return error(405, 'method-not-allowed');
  if (origin !== previewOrigin) return error(403, 'qa-not-authorized');

  const uids = [config.operator, config.korean, config.mongolian];
  if (!uids.every(Boolean) || new Set(uids).size !== uids.length) {
    return error(404, 'qa-not-configured');
  }
  const token = /^Bearer ([a-zA-Z0-9_.-]{1,8192})$/.exec(authorization ?? '')?.[1];
  if (!token) return error(401, 'authentication-required');

  let identity;
  try {
    identity = await verify(token);
  } catch {
    return error(401, 'authentication-required');
  }
  const role = roles.find(role => config[role] === identity.uid);
  const provider = identity.firebase?.sign_in_provider;
  const approvedCustomSession = provider === 'custom' &&
    (identity.tongyeokQaPreviewRole === role || identity.tongyeokQaRole === role);
  if (!role || (provider !== 'password' && !approvedCustomSession)) {
    return error(403, 'qa-not-authorized');
  }
  if (!roles.includes(target) || target === role) {
    return error(400, 'invalid-qa-target');
  }

  const uid = config[target];
  try {
    const token = await issue(uid, {tongyeokQaPreviewRole: target});
    return {status: 200, body: {token, uid}};
  } catch {
    return error(503, 'token-unavailable');
  }
}
