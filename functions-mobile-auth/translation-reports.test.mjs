import assert from 'node:assert/strict';
import test from 'node:test';
import {Firestore, Timestamp} from 'firebase-admin/firestore';
import {reportRequest, reviewTranslationReports, submitTranslationReport} from './translation-reports.mjs';

test('reports require valid document IDs and deduplicate message IDs', () => {
  assert.equal(reportRequest({roomId: 'other/room', messageIds: ['a']}), null);
  assert.deepEqual(reportRequest({roomId: 'room-1', messageIds: ['b', 'a', 'b']}),
    {roomId: 'room-1', messageIds: ['a', 'b']});
});

test('a member can submit selected translations with the complete timeline exactly once', async t => {
  if (!process.env.FIRESTORE_EMULATOR_HOST) return t.skip('Firestore emulator required');
  const db = new Firestore({projectId: 'demo-tongyeok-translation-reports'});
  t.after(() => db.terminate());
  const room = db.collection('conversations').doc();
  const author = 'qa-author';
  const peer = 'qa-peer';
  await db.doc('users/' + author).set({});
  await db.doc('users/qa-outsider').set({});
  await room.set({participants: [author, peer]});
  const messages = room.collection('messages');
  const put = (id, value) => messages.doc(id).set({
    timestamp: Timestamp.fromMillis(1700000000000 + id.charCodeAt(0)),
    ...value,
  });
  await put('a', {senderId: author, sourceLang: 'ko', originalText: '내일 몇 시에 만나요?'});
  await put('b', {
    senderId: peer, sourceLang: 'mn', originalText: 'Өглөө есөн цагт уулзъя.',
    translations: {ko: '저녁 9시에 만나요.'},
  });
  await put('c', {senderId: author, sourceLang: 'ko', originalText: '아침 아닌가요?'});
  const request = {roomId: room.id, messageIds: ['b']};
  assert.equal((await submitTranslationReport(db, 'qa-outsider', request)).status, 403);
  assert.equal((await submitTranslationReport(db, author, {...request, messageIds: ['a']})).status, 400);
  const result = await submitTranslationReport(db, author, request);
  assert.equal(result.status, 200);
  assert.deepEqual(await submitTranslationReport(db, author, request), result);
  const context = await reviewTranslationReports(db, 'reviewer', {action: 'context', reportId: result.id});
  assert.deepEqual(context.messages.map(message => message.id), ['a', 'b', 'c']);
  assert.equal(context.messages[1].translation, '저녁 9시에 만나요.');
  const approved = await reviewTranslationReports(db, 'reviewer', {
    action: 'approve', reportId: result.id, messageId: 'b', translation: '오전 9시에 만나요.',
  });
  assert.equal(approved.status, 200);
  const history = await reviewTranslationReports(db, 'reviewer', {action: 'history'});
  assert.equal(history.records.find(record => record.original === context.messages[1].original).translation,
    '오전 9시에 만나요.');
});
