import {initializeApp} from 'firebase-admin/app';
import {getAuth} from 'firebase-admin/auth';
import {getFirestore} from 'firebase-admin/firestore';
import {onRequest} from 'firebase-functions/v2/https';
import {exchangeMobileLogin} from './mobile-login.mjs';
import {qaAccess} from './qa-access.mjs';
import {previewQaAccess} from './qa-preview-access.mjs';
import {matchContactNumbers} from './contact-matching.mjs';
import {reviewTranslationReports, submitTranslationReport} from './translation-reports.mjs';

initializeApp();

const reviewUids = new Set(
  (process.env.TONGYEOK_REVIEW_UIDS ?? '').split(',').map(uid => uid.trim()).filter(Boolean),
);

export const translationReportApi = onRequest({
  region: 'asia-northeast3',
  cors: false,
  maxInstances: 3,
  timeoutSeconds: 120,
  serviceAccount: 'tongyeok-ad-rewards@tongyeok-talk-lab-20261024.iam.gserviceaccount.com',
}, async (req, res) => {
  res.set('Cache-Control', 'no-store');
  if (req.method !== 'POST') return res.sendStatus(405);
  const token = /^Bearer ([A-Za-z0-9_.-]{1,8192})$/.exec(req.get('authorization') ?? '')?.[1];
  if (!token) return res.sendStatus(401);
  let identity;
  try {
    identity = await getAuth().verifyIdToken(token, true);
  } catch {
    return res.sendStatus(401);
  }
  const body = req.body;
  if (!body || typeof body.action !== 'string') return res.sendStatus(400);
  if (body.action !== 'submit' && identity.translationReviewer !== true) return res.sendStatus(403);
  try {
    const db = getFirestore();
    const result = body.action === 'submit'
      ? await submitTranslationReport(db, identity.uid, body)
      : await reviewTranslationReports(db, identity.uid, body);
    const {status, ...payload} = result;
    return res.status(status).json(payload);
  } catch (error) {
    console.error('translation_report_failed', error.code ?? 'unknown');
    return res.sendStatus(503);
  }
});

export const contactMatchNumbers = onRequest({
  region: 'asia-northeast3',
  cors: false,
  maxInstances: 2,
  timeoutSeconds: 10,
  serviceAccount: 'tongyeok-ad-rewards@tongyeok-talk-lab-20261024.iam.gserviceaccount.com',
}, async (req, res) => {
  res.set('Cache-Control', 'no-store');
  if (req.method !== 'POST') return res.sendStatus(405);
  const token = /^Bearer ([A-Za-z0-9_.-]{1,8192})$/.exec(req.get('authorization') ?? '')?.[1];
  if (!token) return res.sendStatus(401);
  let uid;
  try {
    ({uid} = await getAuth().verifyIdToken(token));
  } catch {
    return res.sendStatus(401);
  }
  const db = getFirestore();
  try {
    const [viewer, feature] = await db.getAll(
      db.doc('users/' + uid),
      db.doc('featureFlags/androidContactNames'),
    );
    if (!viewer.exists || viewer.data()?.deleted === true) return res.sendStatus(403);
    if (feature.data()?.enabled !== true) return res.json({});
    const matches = await matchContactNumbers(db, uid, req.body?.roomIds);
    return matches === null ? res.sendStatus(400) : res.json(matches);
  } catch {
    return res.sendStatus(503);
  }
});

export const mobileAuthExchange = onRequest({
  region: 'asia-northeast3',
  cors: false,
  maxInstances: 2,
  timeoutSeconds: 15,
  serviceAccount: 'tongyeok-mobile-auth@tongyeok-talk-lab-20261024.iam.gserviceaccount.com',
}, async (req, res) => {
  res.set('Cache-Control', 'no-store');
  if (process.env.GCLOUD_PROJECT !== 'tongyeok-talk-lab-20261024') {
    res.sendStatus(503);
    return;
  }
  const auth = getAuth();
  const purpose = req.body?.purpose;
  if (purpose === 'qa-access' || purpose === 'qa-switch' || purpose === 'qa-preview-switch') {
    const access = purpose === 'qa-preview-switch' ? previewQaAccess : qaAccess;
    const result = await access({
      method: req.method,
      origin: req.get('origin'),
      authorization: req.get('authorization'),
      purpose,
      target: req.body?.target,
      config: {
        operator: process.env.TONGYEOK_QA_OPERATOR_UID,
        korean: process.env.TONGYEOK_QA_KOREAN_UID,
        mongolian: process.env.TONGYEOK_QA_MONGOLIAN_UID,
      },
      verify: token => auth.verifyIdToken(token, true),
      issue: (uid, claims) => auth.createCustomToken(uid, claims),
    });
    res.status(result.status).json(result.body);
    return;
  }
  const result = await exchangeMobileLogin({
    method: req.method,
    authorization: req.get('authorization'),
    purpose,
    provider: req.body?.provider,
    reviewUids,
    verify: token => auth.verifyIdToken(token, true),
    issue: uid => auth.createCustomToken(uid),
  });
  res.status(result.status).json(result.body);
});
