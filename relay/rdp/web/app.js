import './vendor/iron-remote-desktop.js';
import {
  Backend, init, credentialsCallback, displayControl, desktopScaleFactor, keyboardLayout, gfxH264,
} from './vendor/iron-remote-desktop-rdp.js';
import { bindTouch } from './touch.js';

const $ = (id) => document.getElementById(id);
// 주소에서는 지우되 새로 고쳐도 이어지게 이 탭에만 둔다.
if (location.hash.length > 1) sessionStorage.setItem('key', location.hash.slice(1));
const key = sessionStorage.getItem('key') ?? '';
const query = new URLSearchParams(location.search);
history.replaceState(null, '', location.pathname + location.search);

const KOREAN = 0x412;
const FIT = 1;
const CERT_UNKNOWN = 16385;
const reasons = {
  1: '비밀번호가 틀렸습니다', 2: '로그인하지 못했습니다', 3: '이 사용자는 원격으로 접속할 권한이 없습니다',
  5: '중계가 끝났습니다. 명령 팔레트에서 다시 여세요', 6: '서버와 보안 방식이 맞지 않습니다',
};
const relayReasons = {
  2: '서버가 TLS 보안 방식을 받지 않았습니다', 103: '서버에 연결할 수 없습니다. 주소와 원격 데스크톱 설정을 확인하세요',
  105: '서버와 TLS 연결을 맺지 못했습니다', 16384: '서버 인증서가 저장한 것과 다릅니다. 연결을 막았습니다. PC 를 새로 설치했거나 인증서를 바꾼 것이 맞다면 명령 팔레트에서 이 PC 를 지우고 다시 추가하세요',
};

function explain(error) {
  if (typeof error?.kind !== 'function') return error?.message ?? String(error);
  const code = error.rdcleanpathDetails?.()?.errorCode;
  const text = String(error.backtrace?.() ?? error).split('\n')[0];
  if (text.includes('WebSocket connection failed')) return '서버와 연결이 끊어졌습니다';
  return relayReasons[code] ?? reasons[error.kind()] ?? text;
}

// 물리 픽셀로 요청한다. RDP 는 짝수 너비만 받는다.
function stageSize() {
  const box = $('stage').getBoundingClientRect();
  const clamp = (n) => Math.min(8192, Math.max(200, Math.round(n * devicePixelRatio)));
  return { width: clamp(box.width) & ~1, height: clamp(box.height) };
}
const scale = () => Math.min(500, Math.max(100, Math.round(devicePixelRatio * 100)));

let ui;
let live = false;
let asked = { width: 0, height: 0 };

// 컴포넌트보다 먼저 받아 맥 키를 Windows 키로 바꾼다.
const swap = { MetaLeft: ['ControlLeft', 'Control'], MetaRight: ['Lang1', 'HangulMode'] };
const synthetic = new WeakSet();
function emit(type, code, k) {
  const e = new KeyboardEvent(type, { code, key: k, bubbles: true, cancelable: true });
  synthetic.add(e);
  dispatchEvent(e);
}
function translate(e) {
  if (!live || synthetic.has(e) || !$('mac').checked) return;
  if (document.activeElement?.localName !== 'iron-remote-desktop') return;
  const to = swap[e.code];
  if (to) {
    e.preventDefault();
    e.stopImmediatePropagation();
    if (!e.repeat) emit(e.type, ...to);
  } else if (e.type === 'keydown' && e.metaKey) {
    // macOS 는 ⌘ 를 누른 동안 다른 키의 keyup 을 보내지 않는다. 눌린 채로 남지 않게 바로 뗀다.
    e.preventDefault();
    e.stopImmediatePropagation();
    emit('keydown', e.code, e.key);
    emit('keyup', e.code, e.key);
  }
}
addEventListener('keydown', translate, true);
addEventListener('keyup', translate, true);

const status = (text) => { $('status').textContent = text; };

const actions = {
  hangul() { emit('keydown', 'Lang1', 'HangulMode'); emit('keyup', 'Lang1', 'HangulMode'); },
  win: () => ui.metaKey(),
  cad: () => ui.ctrlAltDel(),
  send: () => ui.sendClipboardData(),
  save: () => ui.saveRemoteClipboardData(),
  end: () => ui.shutdown(),
};
$('bar').addEventListener('mousedown', (e) => { if (e.target.dataset.do) e.preventDefault(); });
$('bar').addEventListener('click', async (e) => {
  const act = actions[e.target.dataset.do];
  if (!act) return;
  screen.focus();
  try { await act(); status(''); } catch (error) { status(explain(error)); }
});

const screen = document.createElement('iron-remote-desktop');
screen.setAttribute('scale', 'fit');
screen.setAttribute('flexcenter', 'true');
screen.setAttribute('verbose', 'false');
screen.module = Backend;

// 컴포넌트는 누를 때 좌표를 보내지 않는다. 이동 없이 눌러도(터치, 창 전환 직후) 그 자리가 눌리게 한다.
screen.addEventListener('mousedown', (e) => {
  const canvas = e.composedPath()[0];
  if (canvas.localName !== 'canvas') return;
  canvas.dispatchEvent(new MouseEvent('mousemove', { clientX: e.clientX, clientY: e.clientY, bubbles: true, composed: true }));
}, true);

let resizing;
new ResizeObserver(() => {
  clearTimeout(resizing);
  resizing = setTimeout(() => {
    if (!live) return;
    const size = stageSize();
    if (size.width === asked.width && size.height === asked.height) return;
    asked = size;
    ui.resize(size.width, size.height, scale());
    ui.setScale(FIT);
  }, 250);
}).observe($('stage'));

const ask = (path, body) => fetch(path, { method: 'POST', headers: { 'X-Relay-Key': key }, body })
  .catch(() => { throw new Error('중계가 끝났습니다. 명령 팔레트에서 다시 여세요'); });

// 플러그인이 열었으면 번호표가 있다. 저장한 로그인 정보는 이 번호표로 한 번만 받는다.
const ticket = query.get('ticket');
const withTicket = (path) => `${path}?ticket=${encodeURIComponent(ticket)}`;
let stored = null;
async function restoreLogin() {
  if (!ticket) return;
  $('remember').hidden = false;
  const res = await ask(withTicket('login/take'));
  if (res.status !== 200) return;
  stored = await res.json();
  $('username').value = stored.user;
  $('password').value = stored.password;
  $('save').checked = true;
}

// 로그인에 성공한 뒤에만 저장한다. 저장해 둔 것이 있는데 표시를 끄면 지운다.
async function keepLogin(user, password) {
  const save = $('save').checked;
  const same = save ? stored?.user === user && stored?.password === password : !stored;
  if (!ticket || same) return;
  const res = await ask(withTicket('save'), JSON.stringify(save ? { save, user, password } : { forget: true }));
  if (res.ok) stored = save ? { user, password } : null;
  const what = save ? '저장' : '삭제';
  status(res.ok ? `비밀번호를 ${what}했습니다` : `비밀번호를 ${what}하지 못했습니다. 명령 팔레트에서 다시 열어 로그인하세요`);
}

async function connect() {
  const res = await ask('token');
  if (!res.ok) throw new Error('이 페이지의 열쇠가 맞지 않습니다. 명령 팔레트에서 다시 여세요');
  const { token, target } = await res.json();
  const username = $('username').value;
  const password = $('password').value;
  asked = stageSize();
  const config = ui.configBuilder()
    .withExtension(credentialsCallback(() => ({ username, password })))
    .withDestination(target)
    .withProxyAddress(`ws://${location.host}/rdp`)
    .withAuthToken(token)
    .withDesktopSize(asked)
    .withExtension(desktopScaleFactor(scale()))
    .withExtension(keyboardLayout(KOREAN))
    .withExtension(displayControl(true))
    .withExtension(gfxH264(query.get('h264') === '1'))
    .build();
  return ui.connect(config);
}

// 처음 보는 서버다. 비밀번호를 보내기 전에 중계가 멈췄으니 지문을 보여 주고 묻는다.
let offered = '';
async function offerCert() {
  offered = (await (await ask('token')).json()).cert;
  $('fingerprint').textContent = offered.toUpperCase().match(/.{4}/g).join(' ');
  $('cert').hidden = false;
  return '';
}
$('distrust').addEventListener('click', () => { $('cert').hidden = true; });
$('trust').addEventListener('click', async () => {
  $('cert').hidden = true;
  try {
    const res = await ask('trust', offered);
    if (res.ok) $('login').requestSubmit();
    else $('message').textContent = '그사이 서버 인증서가 바뀌었습니다. 다시 연결하세요';
  } catch (error) { $('message').textContent = explain(error); }
});

$('login').addEventListener('submit', async (e) => {
  e.preventDefault();
  $('connect').disabled = true;
  $('message').textContent = '연결하는 중…';
  $('session').hidden = false;
  $('login').hidden = true;
  $('cert').hidden = true;
  let ended;
  try {
    const user = $('username').value;
    const password = $('password').value;
    const session = await connect();
    // 저장하기로 했으면 끊겼을 때 바로 다시 연결할 수 있게 둔다.
    if (!$('save').checked) $('password').value = '';
    live = true;
    status('');
    ui.setVisibility(true);
    screen.focus();
    keepLogin(user, password).catch((error) => status(explain(error)));
    ended = (await session.run()).reason();
  } catch (error) {
    ended = error?.rdcleanpathDetails?.()?.errorCode === CERT_UNKNOWN
      ? await offerCert().catch(explain) : explain(error);
  }
  live = false;
  $('session').hidden = true;
  $('login').hidden = false;
  $('connect').disabled = false;
  $('message').textContent = ended;
});

screen.addEventListener('ready', async (e) => {
  ui = e.detail.irgUserInteraction;
  ui.onWarningCallback((text) => status(text));
  ui.onClipboardRemoteUpdateCallback(() => status('원격에서 복사했습니다. "클립보드 가져오기"를 누르세요'));
  // resize 는 물리 픽셀 값을 CSS 크기로도 쓰고, 서버가 해상도를 바꾼 뒤에는 비율을 다시 재지 않는다.
  new MutationObserver(() => { if (live) ui.setScale(FIT); })
    .observe(screen.shadowRoot.querySelector('canvas'), { attributeFilter: ['width', 'height'] });
  bindTouch(screen, screen.shadowRoot.querySelector('canvas'));
  await init(query.get('log') ?? 'WARN');
  await restoring;
  $('connect').disabled = false;
  if (stored) $('login').requestSubmit();
});
$('username').value = query.get('user') ?? '';
if ($('username').value) $('password').focus();
const restoring = restoreLogin().catch((error) => { $('message').textContent = explain(error); });
setInterval(() => fetch('alive').catch(() => {}), 60_000);
$('stage').append(screen);
ask('token')
  .then((r) => r.ok ? r.json() : null)
  .then((v) => { if (v) { $('target').textContent = v.target; document.title = `RDP ${v.target}`; } })
  .catch((error) => { $('message').textContent = explain(error); });
