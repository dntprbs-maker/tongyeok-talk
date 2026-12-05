// Run with Node's test runner and Playwright available. CHROMIUM_PATH can
// select an installed browser. All HTTP requests stay inside the test fixture.
const { before, after, test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require('playwright');

const html = fs.readFileSync(path.join(__dirname, '../../hosting/guest-entry.html'), 'utf8');
const id = '1'.repeat(40);
const secret = '2'.repeat(64);
const token = '3'.repeat(64);
const url = 'https://guest.test/guest?room=' + id;
const invite = url + '#invite=' + secret;
let browser;
before(async () => {
  browser = await chromium.launch({ executablePath: process.env.CHROMIUM_PATH, headless: true });
});
after(async () => { if (browser) await browser.close(); });

async function guest(t, handle) {
  const context = await browser.newContext({ viewport: { width: 320, height: 640 } });
  t.after(() => context.close());
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  t.after(() => assert.deepEqual(errors, []));
  const calls = [];
  await context.route('**/*', async route => {
    const request = route.request();
    const target = new URL(request.url());
    assert.equal(target.origin, 'https://guest.test');
    if (target.pathname === '/guest') {
      return route.fulfill({ contentType: 'text/html; charset=utf-8', body: html });
    }
    if (!target.pathname.startsWith('/guest-api/')) return route.fulfill({ status: 204 });
    const action = target.pathname.split('/').pop();
    const call = { action, body: request.postDataJSON(), authorization: request.headers().authorization };
    calls.push(call);
    const result = handle(call, calls);
    if (result === 'disconnect') return route.abort();
    return route.fulfill({ status: result.status || 200, json: result.body });
  });
  return { page, calls };
}

const room = { status: 'active', ownerName: 'test', messages: [] };
test('no invitation does not enter or create a room', async t => {
  const { page, calls } = await guest(t, () => ({ status: 400, body: {} }));
  await page.goto(url);
  await page.locator('#ended').waitFor();
  assert.deepEqual(calls, []);
});

test('real invitation opens chat, recovers a lost response, then restores without entering again', async t => {
  let tries = 0;
  const { page, calls } = await guest(t, call => {
    if (call.action === 'enter') {
      if (++tries === 1) return 'disconnect';
      return { body: { token } };
    }
    if (call.action === 'read') return { body: room };
    return { status: 400, body: { error: 'invalid_request' } };
  });
  await page.goto(invite);
  await page.getByRole('button', { name: '다시 연결' }).waitFor();
  assert.equal(page.url(), url);
  await page.getByRole('button', { name: '다시 연결' }).click();
  const input = page.getByRole('textbox', { name: '한국어로 입력하세요' });
  await input.waitFor();
  await page.getByText('test님과 대화').waitFor();
  const enter = calls.filter(call => call.action === 'enter');
  assert.equal(enter.length, 2);
  assert.match(enter[0].body.claim, /^[a-f0-9]{64}$/);
  assert.deepEqual(enter[0].body, { id, secret, claim: enter[0].body.claim });
  assert.deepEqual(enter[1].body, enter[0].body);
  assert.equal(await page.getByRole('checkbox').count(), 0);
  await page.reload();
  await input.waitFor();
  await page.getByText('test님과 대화').waitFor();
  assert.equal(calls.filter(call => call.action === 'enter').length, 2);
  assert.ok(calls.filter(call => call.action === 'read').every(call => call.authorization === 'Bearer ' + token));
});

test('a closed or consumed invitation cannot show the composer', async t => {
  const { page, calls } = await guest(t, () => ({ status: 410, body: { error: 'session_closed' } }));
  await page.goto(invite);
  await page.locator('#ended').waitFor();
  assert.equal(await page.locator('#send').isVisible(), false);
  await page.reload();
  await page.locator('#ended').waitFor();
  assert.equal(calls.length, 1);
});
test('guest chat keeps its header visible and collapses the guide without hiding it', async t => {
  const messages = Array.from({ length: 24 }, (_, i) => ({
    id: String(i), sender: i === 0 ? 'guest' : 'owner',
    original: i === 0 ? '제가 보낸 말' : '상대 원문 ' + i,
    translation: i === 0 ? '숨겨야 할 번역' : '받은 말 ' + i,
    status: 'done',
  }));
  const { page } = await guest(t, call => ({
    body: call.action === 'enter' ? { token } : { ...room, messages },
  }));
  await page.goto(invite);
  await page.getByText('받은 말 23', { exact: true }).waitFor();
  const rules = page.locator('#rules');
  assert.equal(await rules.evaluate(el => el.open), true);
  await page.locator('#messages').hover();
  await page.mouse.wheel(0, -250);
  await page.waitForFunction(() => !document.querySelector('#rules').open);
  assert.equal(await page.locator('header').evaluate(el => el.getBoundingClientRect().top), 0);
  await rules.locator('summary').click();
  assert.equal(await rules.evaluate(el => el.open), true);
  await page.locator('#text').fill('안녕하세요');
  assert.equal(await rules.evaluate(el => el.open), false);
  assert.equal(await page.getByText('숨겨야 할 번역').count(), 0);
  assert.equal(await page.getByText('상대 원문 23', { exact: true }).isVisible(), false);
  await page.locator('.bubble').last().getByRole('button', { name: '상대가 쓴 말 보기' }).click();
  assert.equal(await page.getByText('상대 원문 23', { exact: true }).isVisible(), true);
  assert.equal(await page.getByRole('button', { name: '대화 닫기' }).isVisible(), true);
});
