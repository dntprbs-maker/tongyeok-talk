import assert from 'node:assert/strict';
import test from 'node:test';
import {qaAccess} from './qa-access.mjs';
import {previewQaAccess} from './qa-preview-access.mjs';

const config = {operator: 'owner', korean: 'qa-ko', mongolian: 'qa-mn'};
const preview = 'https://tongyeok-talk-lab-20261024--android2010-oqe1xgt8.web.app';
const passwordSession = {uid: 'qa-ko', firebase: {sign_in_provider: 'password'}};
const previewSession = {
  uid: 'qa-mn', firebase: {sign_in_provider: 'custom'}, tongyeokQaPreviewRole: 'mongolian',
};

function request(overrides = {}) {
  return {
    method: 'POST', origin: preview, authorization: 'Bearer example.id.token', target: 'mongolian',
    config, verify: async () => passwordSession,
    issue: async (uid, claims) => {
      assert.deepEqual(claims, {tongyeokQaPreviewRole: uid === 'qa-ko' ? 'korean' : 'mongolian'});
      return 'issued-' + uid;
    },
    ...overrides,
  };
}

test('a signed in QA account can switch in either direction, with only the preview role', async () => {
  assert.deepEqual(await previewQaAccess(request()), {
    status: 200, body: {token: 'issued-qa-mn', uid: 'qa-mn'},
  });
  assert.deepEqual(await previewQaAccess(request({
    target: 'korean', verify: async () => previewSession,
  })), {
    status: 200, body: {token: 'issued-qa-ko', uid: 'qa-ko'},
  });
  assert.equal((await qaAccess(request({
    purpose: 'qa-switch', target: 'korean', verify: async () => previewSession,
  }))).status, 403);
});

test('only the two configured QA accounts with a verified session can issue preview tokens', async () => {
  const cases = [
    [{origin: 'https://tongyeok-talk-lab-20261024.web.app'}, 403],
    [{origin: undefined}, 403],
    [{method: 'GET'}, 405],
    [{authorization: ''}, 401],
    [{verify: async () => { throw Error('invalid session'); }}, 401],
    [{verify: async () => ({...passwordSession, uid: 'member'})}, 403],
    [{verify: async () => ({...passwordSession, uid: 'owner'})}, 403],
    [{verify: async () => ({uid: 'qa-ko', firebase: {sign_in_provider: 'google.com'}})}, 403],
    [{verify: async () => ({...previewSession, tongyeokQaPreviewRole: 'korean'})}, 403],
    [{target: 'administrator'}, 400],
    [{target: 'korean'}, 400],
    [{config: {...config, mongolian: 'owner'}}, 404],
  ];
  let tokensIssued = 0;
  for (const [overrides, status] of cases) {
    const result = await previewQaAccess(request({
      ...overrides,
      issue: async () => { tokensIssued++; },
    }));
    assert.equal(result.status, status);
  }
  assert.equal(tokensIssued, 0);
});
