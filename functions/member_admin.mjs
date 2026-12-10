import {fulfillAccountDeletion,deletionPolicy} from './account_deletion.mjs';
import {grantCredits} from './worker_common/translation_credits.mjs';

import {searchMembers} from './member_admin_search.mjs';

const adminUid='tongyeok-member-admin';

export async function memberAdminHandler(req,res,{auth,db}) {
  res.set('Cache-Control','no-store');
  if(req.method!=='POST') return res.status(405).json({error:'method'});
  let actor;
  try {
    const bearer=/^Bearer (\S+)$/.exec(req.get('Authorization')||'');
    if(!bearer) return res.status(401).json({error:'login'});
    actor=await auth.verifyIdToken(bearer[1],true);
  } catch {
    return res.status(401).json({error:'login'});
  }
  if(actor.uid!==adminUid||actor.memberAdmin!==true) return res.status(403).json({error:'forbidden'});

  const {uid,action,amount,reason,eventId,confirmation}=req.body||{};
  if(action==='search') {
    try {
      return res.json(await searchMembers(db,req.body));
    } catch(error) {
      if(error.message==='invalid_search') return res.status(400).json({error:'invalid_search'});
      console.error('Member search failed',error.code||error.name);
      return res.status(500).json({error:'operation_failed'});
    }
  }
  if(typeof uid!=='string'||!/^[A-Za-z0-9_-]{1,128}$/.test(uid)||uid===adminUid) {
    return res.status(400).json({error:'invalid_member'});
  }
  const profile=db.doc(`users/${uid}`);
  const deletion=db.doc(`accountDeletionRequests/${uid}`);
  try {
    if(action==='history') {
      const account=auth.getUser(uid).catch(error=>{
        if(error.code==='auth/user-not-found') return null;
        throw error;
      });
      const [user,request,wallet,entries]=await Promise.all([
        account,deletion.get(),db.doc(`translationWallets/${uid}`).get(),
        db.collection(`translationWallets/${uid}/entries`).orderBy('createdAt','desc').limit(30).get(),
      ]);
      return res.json({
        lastSignIn:user?.metadata?.lastSignInTime||null,
        balance:wallet.data()?.balance??null,
        deletionStatus:request.data()?.status??null,
        deletedAt:request.data()?.completedAt?.toDate()?.toISOString()??null,
        entries:entries.docs.map(doc=>{
          const entry=doc.data();
          return {type:entry.type,source:entry.source,amount:entry.amount,
            date:entry.createdAt?.toDate()?.toISOString()??null};
        }),
      });
    }

    if(!Number.isFinite(actor.auth_time)||Math.abs(Date.now()/1000-actor.auth_time)>300) {
      return res.status(403).json({error:'recent_login'});
    }
    if(action==='grant') {
      if(!Number.isSafeInteger(amount)||amount<1||amount>1000000||
        typeof reason!=='string'||!reason.trim()||reason.length>200||
        typeof eventId!=='string'||!/^[0-9a-f-]{36}$/.test(eventId)) {
        return res.status(400).json({error:'invalid_grant'});
      }
      return res.json(await grantCredits(db,{uid,amount,reason:reason.trim(),eventId,grantedBy:actor.uid}));
    }
    if(action==='delete'&&confirmation===uid) {
      const exists=await db.runTransaction(async tx=>{
        const [member,prior]=await tx.getAll(profile,deletion);
        if(!member.exists) return false;
        if(!prior.exists) tx.create(deletion,{uid,status:'requested',policy:deletionPolicy,requestedAt:new Date(),requestedByAdmin:actor.uid});
        return true;
      });
      if(!exists) return res.status(404).json({error:'member_missing'});
      return res.json(await fulfillAccountDeletion(db,auth,{uid,dryRun:false}));
    }
    return res.status(400).json({error:'invalid_action'});
  } catch(error) {
    if(error.message==='credit_user_not_found') return res.status(404).json({error:'member_missing'});
    if(error.message==='credit_event_conflict') return res.status(409).json({error:'grant_conflict'});
    console.error('Member admin operation failed',error.code||error.name);
    return res.status(500).json({error:'operation_failed'});
  }
}
