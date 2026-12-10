import {FieldPath} from 'firebase-admin/firestore';

const pageSize=30;
function member(doc,phone) {
  const data=doc.data();
  return {id:doc.id,displayName:data.displayName,preferredLanguage:data.preferredLanguage,
    createdAt:data.createdAt?.toDate()?.toISOString()??null,deleted:data.deleted===true,...(phone?{phone}:{})};
}

export async function searchMembers(db,{query='',after=null}={}) {
  if(typeof query!=='string'||query.length>64) throw Error('invalid_search');
  query=query.trim();
  const numeric=/^[+\d\s().-]+$/.test(query);
  if(numeric) {
    const digits=query.replace(/\D/g,'');
    if(digits.length<4) return {members:[],next:null};
    if(after!==null&&(typeof after!=='string'||!/^\d{7,15}$/.test(after))) throw Error('invalid_search');
    const directory=db.collection('phoneDirectory').orderBy(FieldPath.documentId());
    const result=[];
    let cursor=after;
    while(result.length<=pageSize) {
      const batch=await (cursor?directory.startAfter(cursor):directory).limit(150).get();
      const matches=batch.docs.filter(doc=>{
        const local=doc.id.startsWith('82')?'0'+doc.id.slice(2):doc.id;
        return (local.includes(digits)||doc.id.includes(digits))&&/^[A-Za-z0-9_-]{1,128}$/.test(doc.data().uid);
      });
      const profiles=matches.length?await db.getAll(...matches.map(doc=>db.doc('users/'+doc.data().uid))):[];
      for(const [i,profile] of profiles.entries()){
        if(profile.exists&&!profile.data().deleted) result.push({record:member(profile,'+'+matches[i].id),cursor:matches[i].id});
      }
      if(batch.size<150) break;
      cursor=batch.docs.at(-1).id;
    }
    return {members:result.slice(0,pageSize).map(item=>item.record),next:result.length>pageSize?result[pageSize-1].cursor:null};
  }

  const users=db.collection('users');
  let listing=query?users.orderBy('displayName').orderBy(FieldPath.documentId()).startAt(query).endAt(query+'\uf8ff'):users.orderBy(FieldPath.documentId());
  if(after!==null){
    if(!Array.isArray(after)||after.length!==(query?2:1)||after.some(value=>typeof value!=='string'||value.length>128)) throw Error('invalid_search');
    listing=listing.startAfter(...after);
  }
  const page=(await listing.limit(pageSize+1).get()).docs;
  const last=page[pageSize-1];
  return {members:page.slice(0,pageSize).map(doc=>member(doc)),
    next:page.length>pageSize?(query?[last.data().displayName,last.id]:[last.id]):null};
}
