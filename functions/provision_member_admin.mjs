import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';

const projectId = process.argv[2];
const password = process.env.TONGYEOK_MEMBER_ADMIN_PASSWORD;
if (!projectId || !password || password.length < 16) {
  console.error('프로젝트 ID와 16자 이상의 관리자 비밀번호를 지정하세요.');
  process.exit(1);
}

initializeApp({ projectId });
const auth = getAuth();
const uid = 'tongyeok-member-admin';
const email = 'member-admin-01000000001@admin.tongyeok.invalid';

try {
  let user;
  try {
    user = await auth.getUser(uid);
  } catch (error) {
    if (error.code !== 'auth/user-not-found') throw error;
    user = await auth.createUser({ uid, email, password });
  }
  if (user.email !== email) throw new Error('관리자 계정 식별자가 일치하지 않습니다.');
  await auth.setCustomUserClaims(uid, { ...user.customClaims, memberAdmin: true });
  if ((await auth.getUser(uid)).customClaims?.memberAdmin !== true) {
    throw new Error('관리자 권한을 확인하지 못했습니다.');
  }
  console.log('관리자 계정과 회원 조회 권한을 확인했습니다.');
} catch (error) {
  console.error('관리자 계정 설정 실패', error.code || error.message);
  process.exitCode = 1;
}
