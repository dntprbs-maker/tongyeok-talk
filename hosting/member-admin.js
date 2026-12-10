'use strict';

const get = id => document.getElementById(id);
const statusText = message => { get('status').textContent = message; };
const login = get('login');
const members = get('members');
const rows = get('rows');
const next = get('next');
const dateFormat = new Intl.DateTimeFormat('ko-KR', { dateStyle: 'medium', timeZone: 'Asia/Seoul' });
let cursor;

if (!globalThis.firebase?.apps?.length) {
  statusText('로그인 서비스를 불러오지 못했습니다.');
} else {
  const app = firebase.initializeApp(firebase.app().options, "member-admin");
  const auth = app.auth();

  const pendingGrants = new Map();

  async function memberAction(uid, action, data = {}) {
    const user = auth.currentUser;
    const token = await user.getIdToken();
    const response = await fetch('/member-admin-api', {
      method: 'POST',
      headers: { Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' },
      body: JSON.stringify({ uid, action, ...data }),
    });
    if (auth.currentUser !== user) return;
    const result = await response.json();
    if (!response.ok) {
      throw new Error(result.error === 'recent_login'
        ? '로그아웃한 뒤 다시 로그인해 주세요.'
        : '처리 결과를 확인하지 못했습니다. 회원 기록을 확인한 뒤 다시 시도해 주세요.');
    }
    return result;
  }

  function memberButton(label, callback) {
    const button = document.createElement('button');
    button.type = 'button';
    button.textContent = label;
    button.addEventListener('click', async () => {
      button.disabled = true;
      try {
        await callback();
      } catch (error) {
        if (auth.currentUser) statusText(error.message);
      } finally {
        button.disabled = false;
      }
    });
    return button;
  }

  async function showHistory(uid, name) {
    const record = await memberAction(uid, 'history');
    if (!record) return;
    const format = value => value ? dateFormat.format(new Date(value)) : '기록 없음';
    const types = { grant: '지급', translation: '번역 사용', translation_failed: '번역 실패' };
    get('history-title').textContent = name + ' 활동 기록';
    get('history-content').textContent = [
      '최근 로그인 · ' + format(record.lastSignIn),
      '남은 문장 · ' + (record.balance ?? '기록 없음'),
      '탈퇴 완료일 · ' + format(record.deletedAt),
      ...record.entries.map(entry =>
        [format(entry.date), types[entry.type] || '이용권 변동', entry.amount ?? '—'].join(' · ')),
    ].join('\n');
    get('history').showModal();
  }

  async function giveCredits(uid, name) {
    const raw = prompt(name + ' 회원에게 지급할 번역 문장 수를 입력해 주세요.');
    if (raw === null) return;
    if (!/^[0-9]+$/.test(raw.trim()) || Number(raw) < 1 || Number(raw) > 1000000) {
      statusText('1부터 1,000,000 사이의 문장 수를 입력해 주세요.');
      return;
    }
    const reason = prompt('지급 사유를 입력해 주세요.');
    if (!reason?.trim() || reason.length > 200) return;
    const key = JSON.stringify([uid, Number(raw), reason.trim()]);
    if (!pendingGrants.has(key)) pendingGrants.set(key, crypto.randomUUID());
    const result = await memberAction(uid, 'grant', {
      amount: Number(raw), reason, eventId: pendingGrants.get(key),
    });
    if (!result) return;
    pendingGrants.delete(key);
    statusText('지급을 확인했습니다. 잔여 ' + result.balance + '문장');
  }

  async function deleteMember(uid, name) {
    if (!confirm(name + ' 회원의 계정을 삭제할까요? 로그인, 연락처, 이용권이 삭제되며 공동 대화 기록은 보존됩니다.')) return;
    if (prompt('계정 삭제를 확인하려면 ‘삭제’를 입력해 주세요.') !== '삭제') return;
    const result = await memberAction(uid, 'delete', { confirmation: uid });
    if (!result) return;
    resetList();
    statusText('계정 탈퇴 처리가 완료됐습니다.');
  }

  const search = get('member-search');
  let generation = 0;
  let pending = false;
  let timer;

  function formatPhone(value) {
    if (!/^[+\d\s().-]+$/.test(value)) return value;
    let digits = value.replace(/\D/g, '');
    if (digits.startsWith('8210')) digits = '0' + digits.slice(2);
    if (!digits.startsWith('010')) return value;
    return [digits.slice(0, 3), digits.slice(3, 7), digits.slice(7)].filter(Boolean).join('-');
  }

  function makeMemberRow(member) {
    const row = document.createElement('li');
    const details = document.createElement('details');
    const summary = document.createElement('summary');
    const name = member.displayName || '회원';
    const strong = document.createElement('strong');
    strong.textContent = name;
    const meta = document.createElement('span');
    const language = { Korean: '한국어', Mongolian: '몽골어' }[member.preferredLanguage];
    meta.textContent = [member.phone && formatPhone(member.phone), language, member.deleted && '탈퇴'].filter(Boolean).join(' · ');
    summary.append(strong, meta);
    details.append(summary);
    const actions = document.createElement('div');
    actions.className = 'row-actions';
    if (member.createdAt) {
      const joined = document.createElement('small');
      joined.textContent = '가입일 ' + dateFormat.format(new Date(member.createdAt));
      actions.append(joined);
    }
    actions.append(memberButton('활동 기록', () => showHistory(member.id, name)));
    if (!member.deleted) actions.append(memberButton('이용권 지급', () => giveCredits(member.id, name)));
    const removal = memberButton(member.deleted ? '탈퇴 처리 확인' : '계정 삭제', () => deleteMember(member.id, name));
    removal.className = 'danger';
    actions.append(removal);
    details.append(actions);
    row.append(details);
    return row;
  }

  async function loadPage(user, after, version = generation) {
    if (!user || pending) return;
    pending = true;
    next.disabled = true;
    statusText('회원 목록을 불러오는 중입니다.');
    try {
      const result = await memberAction(null, 'search', { query: search.value, after });
      if (!result || auth.currentUser !== user || version !== generation) return;
      rows.append(...result.members.map(makeMemberRow));
      cursor = result.next;
      next.hidden = cursor === null;
      statusText(rows.children.length ? '' : '검색 결과가 없습니다.');
    } catch {
      if (auth.currentUser === user && version === generation) {
        statusText('회원 목록을 불러오지 못했습니다.');
        next.hidden = false;
      }
    } finally {
      if (version === generation) {
        pending = false;
        next.disabled = false;
      }
    }
  }

  function resetList({ delay = 0 } = {}) {
    clearTimeout(timer);
    generation += 1;
    const version = generation;
    pending = false;
    cursor = null;
    rows.replaceChildren();
    next.hidden = true;
    const value = search.value.trim();
    if (/^[+\d\s().-]+$/.test(value) && value.replace(/\D/g, '').length < 4) {
      statusText('전화번호를 4자리 이상 입력하세요.');
      return;
    }
    const user = auth.currentUser;
    if (delay) timer = setTimeout(() => loadPage(user, null, version), delay);
    else void loadPage(user, null, version);
  }

  search.addEventListener('input', event => {
    if (event.isComposing) return;
    const position = search.selectionStart;
    const count = search.value.slice(0, position).replace(/\D/g, '').length;
    const formatted = formatPhone(search.value);
    if (formatted !== search.value) {
      search.value = formatted;
      let caret = 0;
      let digits = 0;
      while (caret < formatted.length && digits < count) {
        if (/\d/.test(formatted[caret++])) digits++;
      }
      search.setSelectionRange(caret, caret);
    }
    resetList({ delay: 300 });
  });
  search.addEventListener('compositionend', () => resetList({ delay: 300 }));
  if ('IntersectionObserver' in window) {
    new IntersectionObserver(([entry]) => {
      if (entry.isIntersecting && cursor !== null) void loadPage(auth.currentUser, cursor);
    }, { rootMargin: '120px' }).observe(next);
  }


  auth.onAuthStateChanged(async user => {
    members.hidden = true;
    rows.replaceChildren();
    clearTimeout(timer);
    generation += 1;
    pending = false;
    cursor = null;
    search.value = '';
    if (get('history').open) get('history').close();
    if (!user) {
      login.hidden = false;
      return;
    }
    login.hidden = true;
    try {
      const token = await user.getIdTokenResult();
      if (auth.currentUser !== user) return;
      if (token.claims.memberAdmin === true) {
        members.hidden = false;
        resetList();
        return;
      }
    } catch {
      if (auth.currentUser !== user) return;
    }
    await auth.signOut();
    statusText('회원 관리 권한을 확인할 수 없습니다.');
  });

  login.addEventListener('submit', async event => {
    event.preventDefault();
    const button = login.querySelector('button');
    const password = get('password');
    const digits = get('adminId').value.trim().replaceAll('-', '');
    if (digits !== '01000000001') {
      statusText('관리자 아이디를 확인해 주세요.');
      return;
    }
    button.disabled = true;
    statusText('');
    try {
      await auth.setPersistence(firebase.auth.Auth.Persistence.NONE);
      await auth.signInWithEmailAndPassword('member-admin-01000000001@admin.tongyeok.invalid', password.value);
    } catch {
      statusText('로그인에 실패했습니다. 관리자 아이디와 비밀번호를 확인해 주세요.');
    } finally {
      password.value = '';
      button.disabled = false;
    }
  });

  get('logout').addEventListener('click', async () => {
    await auth.signOut();
    statusText('로그아웃했습니다.');
  });
  next.addEventListener('click', () => loadPage(auth.currentUser, cursor));
}
