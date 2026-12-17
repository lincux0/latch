const root = document.documentElement;
const theme = document.querySelector('#theme');
const menu = document.querySelector('#menu');
const nav = document.querySelector('#nav');
const motion = matchMedia('(prefers-reduced-motion: reduce)');
const finePointer = matchMedia('(hover: hover) and (pointer: fine)');

function setNight(enabled) {
  root.classList.toggle('night', enabled);
  theme.setAttribute('aria-pressed', String(enabled));
  document.querySelector('meta[name=theme-color]').content = enabled ? '#102b39' : '#faf1df';
}

try {
  setNight(localStorage.getItem('latch-night') === 'true');
} catch {
  // Local storage can be unavailable when the page is opened as a file.
}
theme.addEventListener('click', () => {
  setNight(!root.classList.contains('night'));
  try { localStorage.setItem('latch-night', theme.getAttribute('aria-pressed')); } catch {}
});

function openNav(open) {
  menu.setAttribute('aria-expanded', String(open));
  nav.classList.toggle('open', open);
}

menu.addEventListener('click', () => {
  const open = !nav.classList.contains('open');
  openNav(open);
  if (open) nav.querySelector('a').focus({ preventScroll:true });
});
document.addEventListener('click', event => {
  if (!menu.contains(event.target)) openNav(false);
});
document.addEventListener('keydown', event => {
  if (event.key === 'Escape' && nav.classList.contains('open')) {
    openNav(false);
    menu.focus();
  }
});

// The phone and the expanded walkthrough share one selection.
const switches = document.querySelectorAll('[data-switch]');
const screens = document.querySelectorAll('[data-screen]');
function selectScreen(index) {
  switches.forEach(button => {
    button.setAttribute('aria-pressed', String(button.dataset.switch === index));
  });
  screens.forEach(screen => { screen.hidden = screen.dataset.screen !== index; });
}
switches.forEach(button => button.addEventListener('click', () => selectScreen(button.dataset.switch)));
function jumpTo(index) {
  selectScreen(index);
  document.querySelector('.choices [aria-pressed=true]').focus({ preventScroll: true });
}
document.querySelector('#handoff').addEventListener('click', () => jumpTo('2'));
document.querySelector('#restart').addEventListener('click', () => jumpTo('0'));

// Local illustrative data only. Never poll a server or execute a command.
const graphs = [...document.querySelectorAll('[data-graph]')];
const samples = [
  [15,14,18,12,17,19,35,27,21,29,19,15,13,18,24,18,20,28,60,49,31,26,30,23,29,19,21,36,24,28,23,26,24.6],
  [42,40,39,42,41,47,45,46,42,48,47,54,49,56,57,60,52,57,51,55,50,53,57,52,54,59,55,57,56,57,56,58],
  [25,25,25,26,26,26,26,27,27,27,27,26,26,27,28,29,29,30,31,30,30,31,31,31,33,34,34,35,35,36,36,37],
  [14,16,7,15,23,10,22,17,46,23,12,15,31,8,35,55,25,11,14,27,16,24,20,54,33,16,20,10,20,15,28,19],
];
const areas = graphs.map((svg, index) => {
  const id = 'fill-' + index;
  svg.innerHTML = `
    <defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1">
      <stop stop-color="var(--line)" stop-opacity=".36"/>
      <stop offset="1" stop-color="var(--line)" stop-opacity="0"/>
    </linearGradient></defs>
    <path fill="url(#${id})"/>
    <path fill="none" stroke="var(--line)" stroke-width="2" stroke-linejoin="round" stroke-linecap="round"/>`;
  return svg.querySelectorAll('path');
});

function drawGraphs() {
  graphs.forEach((svg, index) => {
    const data = samples[index % 4];
    const { width, height } = svg.viewBox.baseVal;
    const points = data.map((value, n) => {
      const x = n * width / (data.length - 1);
      const y = height * (1 - value / 78);
      return x.toFixed(1) + ' ' + y.toFixed(1);
    });
    const line = 'M' + points.join(' L');
    areas[index][0].setAttribute('d', line + ' V' + height + ' H0 Z');
    areas[index][1].setAttribute('d', line);
  });
}

drawGraphs();
const cpu = document.querySelector('#cpu');
const phoneCpu = document.querySelector('.mint strong');
const visible = new Set();
let timer;
function refresh() {
  const cpuData = samples[0];
  cpuData.shift();
  const value = 23 + Math.random() * 10 + (Math.random() > .88 ? 25 : 0);
  cpuData.push(value);
  samples[1].shift();
  samples[1].push(58 + Math.random() * 4);
  samples[3].shift();
  samples[3].push(9 + Math.random() * 34);
  cpu.firstChild.nodeValue = phoneCpu.firstChild.nodeValue = value.toFixed(1);
  document.querySelector('.blue strong').firstChild.nodeValue = samples[1].at(-1).toFixed(1);
  document.querySelector('.purple strong').firstChild.nodeValue = (samples[3].at(-1) / 3).toFixed(2);
  drawGraphs();
}
function syncMotion() {
  clearInterval(timer);
  if (visible.size && !motion.matches && !document.hidden) timer = setInterval(refresh, 1900);
}
const observer = new IntersectionObserver(entries => {
  for (const entry of entries) {
    if (entry.isIntersecting) visible.add(entry.target);
    else visible.delete(entry.target);
  }
  syncMotion();
});
graphs.forEach(svg => observer.observe(svg));
document.addEventListener('visibilitychange', syncMotion);
motion.addEventListener('change', syncMotion);

const hero = document.querySelector('.hero');
const panorama = document.querySelector('.panorama');
const phone = document.querySelector('.phone');
hero.addEventListener('pointermove', event => {
  if (motion.matches || !finePointer.matches || event.target.closest('.phone')) return;
  phone.style.setProperty('--ry', (event.clientX / innerWidth - .5) * 8 + 'deg');
  phone.style.setProperty('--rx', (.5 - event.clientY / innerHeight) * 6 + 'deg');
});
hero.addEventListener('pointerleave', () => {
  phone.style.removeProperty('--ry');
  phone.style.removeProperty('--rx');
});
window.addEventListener('scroll', () => {
  if (scrollY < innerHeight * 1.5) {
    panorama.style.setProperty('--travel', (motion.matches ? 0 : -Math.min(scrollY * .055, 26)) + 'px');
  }
}, { passive:true });

// Pop content in whenever it scrolls into view, and rearm it once it leaves.
const revealTargets = document.querySelectorAll('.intro,.showcase,.scanner,.faq details,footer .wrap');
if ('IntersectionObserver' in window) {
  root.classList.add('reveal-armed');
  const revealObserver = new IntersectionObserver(entries => {
    for (const entry of entries) {
      if (entry.isIntersecting && entry.intersectionRatio >= .12) entry.target.classList.add('is-visible');
      else if (entry.intersectionRatio === 0) entry.target.classList.remove('is-visible');
    }
  }, { threshold:[0,.12], rootMargin:'0px 0px -6% 0px' });
  revealTargets.forEach(el => {
    el.classList.add('reveal');
    revealObserver.observe(el);
  });
}
