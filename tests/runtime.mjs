import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const html = readFileSync(new URL('../index.html', import.meta.url), 'utf8');
const scripts = [...html.matchAll(/<script(?:\s[^>]*)?>([\s\S]*?)<\/script>/gi)]
  .map((match) => match[1]).filter((script) => script.trim());
assert.equal(scripts.length, 1, 'expected one inline ACE Path application script');

function makeBrowser({ failExternalScripts = false } = {}) {
  const elements = new Map();
  const timers = [];
  const loadListeners = [];
  const insertedScripts = [];
  const stored = new Map();
  const pageIds = ['subjects','subjectDetail','notes','noteDetail','resources','adminResources','practice','progress','profile'];

  function element(id = '') {
    const classes = new Set();
    return {
      id, textContent: '', innerHTML: '', value: '', className: '', style: {}, dataset: {},
      children: [], disabled: false,
      classList: {
        add: (...names) => names.forEach((name) => classes.add(name)),
        remove: (...names) => names.forEach((name) => classes.delete(name)),
        contains: (name) => classes.has(name),
        toggle: (name, force) => {
          const shouldAdd = force === undefined ? !classes.has(name) : Boolean(force);
          if (shouldAdd) classes.add(name); else classes.delete(name);
          return shouldAdd;
        }
      },
      appendChild(child) { this.children.push(child); return child; },
      replaceChildren(...children) { this.children = children; },
      remove() { this.removed = true; },
      addEventListener() {}, reset() {}, setAttribute() {}, focus() {}
    };
  }

  const document = {
    getElementById(id) {
      if (!elements.has(id)) elements.set(id, element(id));
      return elements.get(id);
    },
    createElement(tag) { return element(tag); },
    head: { appendChild(script) { insertedScripts.push(script); if (failExternalScripts) script.onerror?.(); return script; } },
    querySelectorAll(selector) {
      if (selector === '.page') return pageIds.map((id) => this.getElementById(id));
      return [];
    },
    querySelector() { return null; }
  };
  const window = {
    ACEPATH_CONFIG: {},
    location: { origin: 'https://acepath-seven.vercel.app' },
    addEventListener(name, callback) { if (name === 'load') loadListeners.push(callback); },
    scrollTo() {}
  };
  const sandbox = {
    document, window,
    localStorage: { getItem(key) { return stored.has(key) ? stored.get(key) : null; }, setItem(key, value) { stored.set(key, value); } },
    setTimeout(callback) { timers.push(callback); return timers.length; },
    clearTimeout() {},
    console: { log() {}, warn() {}, error() {} },
    confirm() { return true; },
    crypto: { randomUUID: () => 'test-id' },
    URL, Date, Math
  };
  vm.createContext(sandbox);
  return { sandbox, document, timers, loadListeners, insertedScripts, stored };
}

function flushTimers(timers) {
  let count = 0;
  while (timers.length) {
    assert.ok(count++ < 30, 'timer queue did not settle');
    timers.shift()();
  }
}

for (const mode of ['skip', 'automatic']) {
  const browser = makeBrowser();
  assert.doesNotThrow(() => vm.runInContext(scripts[0], browser.sandbox), `inline application must execute (${mode})`);
  assert.equal(vm.runInContext('typeof finishIntro', browser.sandbox), 'function', 'intro handler must register');

  if (mode === 'skip') {
    vm.runInContext('finishIntro()', browser.sandbox);
  } else {
    assert.equal(browser.loadListeners.length, 1, 'intro load handler must register');
    browser.loadListeners[0]();
    assert.equal(browser.document.getElementById('introParticles').children.length, 22, 'intro particles must render');
    flushTimers(browser.timers);
  }
  flushTimers(browser.timers);
  assert.equal(browser.document.getElementById('authGate').classList.contains('hidden'), false, 'auth gate must appear after intro');
  assert.equal(browser.document.getElementById('authWelcome').classList.contains('hidden'), false, 'welcome screen must appear after intro');
  assert.equal(browser.document.getElementById('appShell').classList.contains('hidden'), true, 'app shell remains hidden before authentication');

  vm.runInContext("go('subjectDetail')", browser.sandbox);
  assert.equal(browser.document.getElementById('subjectDetail').classList.contains('active'), true, 'subject detail page must become visible');
  vm.runInContext("go('noteDetail')", browser.sandbox);
  assert.equal(browser.document.getElementById('noteDetail').classList.contains('active'), true, 'note detail page must become visible');
  vm.runInContext("go('subjects')", browser.sandbox);
  assert.equal(browser.document.getElementById('subjects').classList.contains('active'), true, 'subject list page must become visible');
}

// A blocked CDN must not prevent the application script or intro from running.
const offline = makeBrowser({ failExternalScripts: true });
offline.sandbox.window.ACEPATH_CONFIG = {
  url: 'https://example.supabase.co',
  publishableKey: 'sb_publishable_demo'
};
assert.doesNotThrow(() => vm.runInContext(scripts[0], offline.sandbox));
vm.runInContext('finishIntro()', offline.sandbox);
flushTimers(offline.timers);
await new Promise((resolve) => setImmediate(resolve));
assert.equal(offline.insertedScripts.length, 2, 'the SDK loader must try both CDNs');
assert.equal(offline.document.getElementById('authGate').classList.contains('hidden'), false, 'the welcome/auth screen must still appear when the SDK CDNs fail');
assert.match(offline.document.getElementById('authConfigNotice').textContent, /Google sign-in is temporarily unavailable/i, 'the learner should see a useful offline message');


// Guest mode must work without Supabase or email verification and save locally.
const guest = makeBrowser();
assert.doesNotThrow(() => vm.runInContext(scripts[0], guest.sandbox));
guest.sandbox.updateProfileCard = () => {};
guest.sandbox.updateHomeStats = () => {};
vm.runInContext('startGuestMode()', guest.sandbox);
assert.equal(guest.document.getElementById('appShell').classList.contains('hidden'), false, 'guest mode must enter the learning app');
assert.equal(guest.document.getElementById('authGate').classList.contains('hidden'), true, 'guest mode must close the welcome screen');
assert.equal(vm.runInContext('currentUser === null && state.name === "Guest Learner" && state.role === "student"', guest.sandbox), true, 'guest must have a local learner profile');
assert.ok(guest.stored.has('acepath_state_guest'), 'guest progress must be saved in local storage');

// Google button must call Supabase OAuth with the Google provider and return to ACE Path.
const google = makeBrowser();
assert.doesNotThrow(() => vm.runInContext(scripts[0], google.sandbox));
vm.runInContext(`supabaseClient = {
  auth: {
    async signInWithOAuth(options) { window.__oauthOptions = options; return { error: null }; }
  }
}`, google.sandbox);
await vm.runInContext('signInGoogle()', google.sandbox);
assert.equal(google.sandbox.window.__oauthOptions.provider, 'google', 'Google button must use the Google OAuth provider');
assert.equal(google.sandbox.window.__oauthOptions.options.redirectTo, 'https://acepath-seven.vercel.app', 'Google OAuth must return to the live ACE Path site');

console.log('ACE Path runtime startup and navigation tests passed.');
