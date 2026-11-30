import {createHash} from 'node:crypto';

const idPattern = /^[A-Za-z0-9_.@-]{1,200}$/;
const languagePair = new Set(['ko:mn', 'mn:ko']);
const digest = parts => createHash('sha256').update(JSON.stringify(parts)).digest('hex');
const validId = id => typeof id === 'string' && idPattern.test(id) && !['.', '..'].includes(id);

export function reportRequest(body) {
  if (!validId(body?.roomId) || !Array.isArray(body.messageIds) ||
      !body.messageIds.length || body.messageIds.length > 50 ||
      !body.messageIds.every(validId)) return null;
  return {roomId: body.roomId, messageIds: [...new Set(body.messageIds)].sort()};
}

function messageContents(doc, userTranslation) {
  const data = doc.data();
  const source = data.sourceLang ?? 'ko';
  const target = userTranslation?.language ?? data.targetLang ?? (source === 'ko' ? 'mn' : 'ko');
  return {
    id: doc.id,
    time: data.timestamp?.toMillis?.() ?? null,
    source: source ?? null,
    target: target ?? null,
    original: typeof data.originalText === 'string' ? data.originalText : '',
    translation: userTranslation?.translation ??
      (typeof data.translations?.[target] === 'string' ? data.translations[target] : ''),
  };
}

export async function submitTranslationReport(db, uid, body) {
  const input = reportRequest(body);
  if (!input) return {status: 400};
  const {roomId, messageIds} = input;
  const room = db.collection('conversations').doc(roomId);
  const report = db.collection('_translationReviewReports').doc(digest([roomId, uid, messageIds]));
  return db.runTransaction(async tx => {
    const [profile, conversation, existing] = await tx.getAll(db.doc('users/' + uid), room, report);
    if (!profile.exists || profile.data()?.deleted === true ||
        !conversation.data()?.participants?.includes(uid)) return {status: 403};
    if (existing.exists) return {status: 200, id: report.id};
    const snapshot = await tx.get(room.collection('messages').orderBy('timestamp'));
    const selectedIds = new Set(messageIds);
    const selected = snapshot.docs.filter(doc => selectedIds.has(doc.id));
    if (selected.length !== selectedIds.size ||
        selected.some(doc => doc.data().senderId === uid)) return {status: 400};
    const managed = selected.filter(doc => doc.data().creditManaged === true);
    const translations = managed.length ? await tx.getAll(...managed.map(doc =>
      doc.ref.collection('creditTranslations').doc(uid))) : [];
    const byId = new Map(translations.map(doc => [doc.ref.parent.parent.id, doc.data()]));
    const flagged = selected.map(doc => messageContents(doc, byId.get(doc.id)));
    if (flagged.some(msg => !msg.original || !msg.translation ||
        !languagePair.has(msg.source + ':' + msg.target))) return {status: 400};
    const messages = snapshot.docs.map(doc => messageContents(doc, byId.get(doc.id)));
    const chunks = [];
    let chunk = [];
    let size = 0;
    let total = 0;
    for (const message of messages) {
      const bytes = Buffer.byteLength(JSON.stringify(message));
      if (bytes > 300000 || (total += bytes) > 4000000) return {status: 413};
      if (size + bytes > 300000) {
        chunks.push(chunk);
        chunk = [];
        size = 0;
      }
      chunk.push(message);
      size += bytes;
    }
    if (chunk.length) chunks.push(chunk);
    tx.create(report, {
      status: 'pending', receivedAt: new Date(), flagged, chunkCount: chunks.length,
    });
    chunks.forEach((messages, index) => tx.create(report.collection('context').doc(String(index)), {
      index, messages,
    }));
    return {status: 200, id: report.id};
  });
}

export async function reviewTranslationReports(db, uid, body) {
  const collection = db.collection('_translationReviewReports');
  if (body.action === 'list') {
    const snapshot = await collection.orderBy('receivedAt', 'desc').limit(50).get();
    const records = snapshot.docs.map(doc => {
      const {receivedAt, status, flagged} = doc.data();
      return {id: doc.id, receivedAt: receivedAt.toMillis(), status, flagged};
    });
    return {status: 200, records};
  }
  if (body.action === 'history') {
    const snapshot = await db.collection('_translationDictionaryHistory').orderBy('registeredAt', 'desc').limit(50).get();
    return {status: 200, records: snapshot.docs.map(doc => ({id: doc.id, ...doc.data()}))};
  }
  if (body.action === 'approveVariant') return approveVariant(db, uid, body);
  if (!validId(body.reportId)) return {status: 400};
  const report = collection.doc(body.reportId);
  if (body.action === 'context') {
    const snapshot = await report.collection('context').orderBy('index').get();
    return {status: 200, messages: snapshot.docs.flatMap(doc => doc.data().messages)};
  }
  const corrected = typeof body.translation === 'string' ? body.translation.trim() : '';
  const reason = typeof body.reason === 'string' ? body.reason.trim() : '';
  if (body.action !== 'approve' || !validId(body.messageId) || !corrected ||
      corrected.length > 2000 || reason.length > 1000) return {status: 400};
  return db.runTransaction(async tx => {
    const snapshot = await tx.get(report);
    const data = snapshot.data();
    const message = data?.flagged.find(item => item.id === body.messageId);
    if (!message) return {status: 404};
    const key = digest([message.source, message.target, message.original.normalize('NFC').trim()]);
    const correction = report.collection('corrections').doc(message.id);
    const entry = db.collection('_groupTranslationDictionary').doc(key);
    const [prior, saved] = await tx.getAll(entry, correction);
    if (saved.exists) return {status: 409};
    const previous = prior.data()?.translation ?? null;
    const registeredAt = new Date();
    tx.set(entry, {translation: corrected, approved: true, provenance: 'reviewed'}, {merge: true});
    const audit = {original: message.original, source: message.source, target: message.target,
      translation: corrected, previous, reason, provenance: 'reviewed', registeredAt, reviewer: uid};
    tx.create(correction, audit);
    tx.create(db.collection('_translationDictionaryHistory').doc(), audit);
    const reviewCount = (data.reviewCount ?? 0) + 1;
    tx.update(report, {status: reviewCount === data.flagged.length ? 'reviewed' : 'pending', reviewCount});
    return {status: 200};
  });
}

async function approveVariant(db, uid, body) {
  const corrected = typeof body.translation === 'string' ? body.translation.trim() : '';
  const reason = typeof body.reason === 'string' ? body.reason.trim() : '';
  if (!validId(body.historyId) || !validId(body.variantId) || !corrected ||
      corrected.length > 2000 || reason.length > 1000) return {status: 400};
  const history = db.collection('_translationDictionaryHistory');
  const candidate = history.doc(body.historyId);
  const entry = db.collection('_groupTranslationDictionary').doc(body.variantId);
  return db.runTransaction(async tx => {
    const [record, prior] = await tx.getAll(candidate, entry);
    const data = record.data();
    const variant = data?.variants?.[body.variantId];
    if (data?.provenance !== 'variant_candidate' || !variant ||
        !languagePair.has(data.source + ':' + data.target)) return {status: 404};
    if (prior.data()?.approved) return {status: 409};
    const audit = {
      original: variant.original, source: data.source, target: data.target,
      translation: corrected, previous: variant.translation, reason,
      count: variant.count, provenance: 'reviewed', registeredAt: new Date(), reviewer: uid,
    };
    tx.set(entry, {translation: corrected, approved: true, provenance: 'reviewed'}, {merge: true});
    tx.create(history.doc(), audit);
    return {status: 200};
  });
}
