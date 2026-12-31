// 손가락을 원격 마우스로 바꾼다: 톡 = 클릭, 길게 누르기·두 손가락 톡 = 오른쪽 클릭, 끌기 = 스크롤.
const HOLD_MS = 400; // Tern 의 길게 누르기 메뉴보다 먼저 보낸다.
const SLOP = 10;
const DOUBLE_MS = 400;
const DOUBLE_SLOP = 30;

export function bindTouch(host, canvas) {
  let g = null;
  let last = { x: 0, y: 0, at: 0 };

  const mouse = (type, p, button = 0) => canvas.dispatchEvent(new MouseEvent(type, {
    clientX: p.x, clientY: p.y, button, bubbles: true, composed: true, cancelable: true,
  }));
  const click = (p, button) => {
    mouse('mousemove', p);
    mouse('mousedown', p, button);
    mouse('mouseup', p, button);
  };
  const center = (touches) => {
    const n = touches.length;
    let x = 0;
    let y = 0;
    for (const t of touches) { x += t.clientX / n; y += t.clientY / n; }
    return { x, y };
  };
  const finish = () => { clearTimeout(g?.timer); g = null; };

  const start = (e) => {
    e.preventDefault(); // 브라우저가 만드는 마우스 이벤트와 확대·선택을 막는다.
    canvas.focus({ preventScroll: true });
    const p = center(e.touches);
    clearTimeout(g?.timer);
    g = { from: p, at: p, fingers: Math.max(g?.fingers ?? 0, e.touches.length), moved: g?.moved ?? false, done: g?.done ?? false };
    if (g.fingers === 1) {
      const mine = g;
      g.timer = setTimeout(() => {
        if (g !== mine || g.moved) return;
        g.done = true;
        click(g.from, 2);
      }, HOLD_MS);
    }
  };
  const move = (e) => {
    e.preventDefault();
    if (!g || g.done) return;
    const p = center(e.touches);
    if (!g.moved) {
      if (Math.hypot(p.x - g.from.x, p.y - g.from.y) < SLOP) return;
      g.moved = true;
      clearTimeout(g.timer);
      mouse('mousemove', g.from);
    }
    canvas.dispatchEvent(new WheelEvent('wheel', {
      clientX: p.x, clientY: p.y, deltaX: g.at.x - p.x, deltaY: g.at.y - p.y,
      bubbles: true, composed: true, cancelable: true,
    }));
    g.at = p;
  };
  const end = (e) => {
    e.preventDefault();
    if (!g) return;
    if (e.touches.length > 0) {
      g.at = center(e.touches); // 손가락 하나를 떼며 중심이 튀는 것을 스크롤로 보지 않는다.
      return;
    }
    if (!g.moved && !g.done) {
      if (g.fingers > 1) {
        click(g.from, 2);
      } else {
        // 두 번째 톡이 조금 어긋나도 Windows 가 두 번 누르기로 보게 첫 자리에 맞춘다.
        const near = e.timeStamp - last.at < DOUBLE_MS && Math.hypot(g.from.x - last.x, g.from.y - last.y) < DOUBLE_SLOP;
        const p = near ? last : g.from;
        click(p, 0);
        last = { x: p.x, y: p.y, at: near ? 0 : e.timeStamp };
      }
    }
    finish();
  };

  const opts = { capture: true, passive: false };
  host.addEventListener('touchstart', start, opts);
  host.addEventListener('touchmove', move, opts);
  host.addEventListener('touchend', end, opts);
  host.addEventListener('touchcancel', finish, opts);
  host.addEventListener('contextmenu', (e) => e.preventDefault(), true);
}
