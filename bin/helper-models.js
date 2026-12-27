#!/usr/bin/env node
// helper-models.js: which Gemini and Grok model the wrappers use.
// The lists come from `agy models` and `grok models`, cached in the state folder, so a new model is
// used as soon as the CLI offers it. A model that timed out or was rejected is set aside for 24 h
// and the last one that worked is used instead; the wrapper says so on its first line.
//   update <helper>                                stdin: the CLI's model list; prints ids new since last time
//   choose <helper> <task> <budget-s> [effort]     prints "<model>\x1f<note>"
//   mark <helper> <task> <model> <budget-s> <why>  set a model aside (task "*" and budget 0: for everything)
//   good <helper> <task> <model>                   remember a model that worked
//   drop <helper> <model>                          the CLI rejected it: forget it until it is listed again
//   show | brief | reset
'use strict';
const fs = require('fs');
const path = require('path');
const os = require('os');

const STATE_DIR = process.env.HELPER_STATE_DIR || path.join(os.homedir(), '.cache', 'ask-helpers');
const HELPERS = ['gemini', 'grok'];
const EFFORTS = ['low', 'medium', 'high', 'xhigh'];
const MARK_TTL = Number(process.env.HARNESS_MODEL_MARK_TTL || 24 * 3600);
// Used only until the first list has been read.
const SEED = {
  gemini: EFFORTS.map((e) => `gemini-4-hydrogen-${e}`),
  grok: ['grok-4.7', 'grok-4.5'],
};
// Gemini families of one version, best first. Names say nothing about age, so this is the one list to
// maintain: newest and strongest coder first. A family that isn't listed is taken to be newer.
const GEMINI_RANK = (process.env.HARNESS_GEMINI_RANK || 'neon carbon hydrogen argon').split(/\s+/);

const file = (name) => path.join(STATE_DIR, name);
const now = () => Math.floor(Date.now() / 1000);

function readRows(name) {
  try {
    return fs.readFileSync(file(name), 'utf8').split('\n').filter(Boolean).map((l) => l.split('\t'));
  } catch { return []; }
}

function writeRows(name, rows) {
  fs.mkdirSync(STATE_DIR, { recursive: true });
  const tmp = file(`${name}.tmp.${process.pid}`);
  fs.writeFileSync(tmp, rows.map((r) => r.join('\t')).join('\n') + (rows.length ? '\n' : ''));
  fs.renameSync(tmp, file(name));
}

// --- one model id -> what it is ---

function describe(helper, id) {
  if (helper === 'grok') {
    const m = /^grok-(\d+(?:\.\d+)?)((?:-[a-z0-9]+)*)$/.exec(id);
    if (!m || /image|imagine|voice|video|vision|tts/.test(m[2])) return null;
    // Compared as decimals: xAI's 4.20 came before 4.3 and 4.5.
    return { base: id, effort: '', version: parseFloat(m[1]), plain: m[2] === '' };
  }
  const m = /^gemini(?:-(\d+(?:\.\d+)?))?-([a-z][a-z0-9]*(?:-[a-z0-9]+)*?)(?:-(low|medium|high|xhigh))?$/.exec(id);
  if (!m || /orchestrator|image|tts|embedding|live|audio|vision/.test(m[2])) return null;
  const effort = m[3] || '';
  return { base: effort ? id.slice(0, -effort.length - 1) : id, effort, version: m[1] ? parseFloat(m[1]) : 0, family: m[2] };
}

function parseList(helper, text) {
  const tokens = text.match(new RegExp(`(?<![A-Za-z0-9./_-])${helper}-[a-z0-9]+(?:[.-][a-z0-9]+)*`, 'g')) || [];
  return [...new Set(tokens)].filter((id) => describe(helper, id));
}

function readCache(helper) {
  return readRows(`models-${helper}`).map(([id, seen]) => ({ id, seen: Number(seen) || 0 }));
}

// Models best first; for Gemini one entry per family, holding its effort variants.
function ranked(helper, entries) {
  const bases = new Map();
  for (const { id, seen } of entries) {
    const d = describe(helper, id);
    if (!d) continue;
    const b = bases.get(d.base) || { ...d, seen, ids: {} };
    b.ids[d.effort] = id;
    b.seen = Math.max(b.seen, seen);
    bases.set(d.base, b);
  }
  const tier = (b) => (/(^|-)(flash|lite|nano|mini|tiny)(-|$)/.test(b.family || '') ? 1 : 0);
  const rank = (b) => GEMINI_RANK.indexOf(b.family); // -1 (not listed) sorts first
  return [...bases.values()].sort((a, b) =>
    b.version - a.version ||
    (helper === 'grok' ? Number(b.plain) - Number(a.plain) : tier(a) - tier(b) || rank(a) - rank(b)) ||
    b.seen - a.seen ||
    a.base.localeCompare(b.base));
}

function models(helper) {
  const cached = ranked(helper, readCache(helper));
  return cached.length ? cached : ranked(helper, SEED[helper].map((id) => ({ id, seen: 0 })));
}

// The family's id at this effort, else the nearest effort below, else above.
function idFor(base, effort) {
  if (base.ids[effort]) return base.ids[effort];
  const at = EFFORTS.indexOf(effort);
  if (at >= 0) {
    for (let i = at - 1; i >= 0; i--) if (base.ids[EFFORTS[i]]) return base.ids[EFFORTS[i]];
    for (let i = at + 1; i < EFFORTS.length; i++) if (base.ids[EFFORTS[i]]) return base.ids[EFFORTS[i]];
  }
  return base.ids[''] || Object.values(base.ids)[0];
}

// --- set-aside and last-good models ---

function readMarks() {
  return readRows('model-marks')
    .map(([helper, task, model, budget, until, why, at]) =>
      ({ helper, task, model, budget: Number(budget), until: Number(until), why, at: Number(at) }))
    .filter((m) => m.until > now());
}

const writeMarks = (marks) =>
  writeRows('model-marks', marks.map((m) => [m.helper, m.task, m.model, m.budget, m.until, m.why, m.at]));

// A timeout under a smaller time limit than this run's says nothing about this run.
function markFor(marks, helper, task, id, budget) {
  return marks.find((m) => m.helper === helper && (m.task === '*' || m.task === task) && m.model === id &&
    (m.budget === 0 || budget <= m.budget));
}

// The last model that worked for this task: the good-models file, else the usage ledger.
function lastGood(helper, task) {
  const row = readRows('model-good').find(([h, t]) => h === helper && t === task);
  if (row) return row[2];
  let lines = [];
  try { lines = fs.readFileSync(file('usage.jsonl'), 'utf8').split('\n'); } catch {}
  for (let i = lines.length - 1; i >= 0; i--) {
    try {
      const e = JSON.parse(lines[i]);
      if (e.helper === helper && e.task === task && e.ok && e.model) return e.model;
    } catch {}
  }
  return '';
}

const ago = (s) => (s >= 7200 ? `${Math.round(s / 3600)}h` : `${Math.max(1, Math.round(s / 60))}m`);

function choose(helper, task, budget, effort) {
  const list = models(helper);
  const newest = idFor(list[0], effort);
  const marks = readMarks();
  const mark = markFor(marks, helper, task, newest, budget);
  if (!mark) return [newest, ''];
  const good = describe(helper, lastGood(helper, task));
  const goodBase = good && list.find((b) => b.base === good.base);
  const fallback = [goodBase, ...list.slice(1)].filter(Boolean)
    .map((b) => idFor(b, effort))
    .find((id) => !markFor(marks, helper, task, id, budget));
  const what = `newest ${newest} ${mark.why} ${ago(now() - mark.at)} ago`;
  if (!fallback) return [newest, ` (${what}; no other model to fall back to)`];
  return [fallback, ` (${what}; tries it again in ${ago(mark.until - now())})`];
}

// --- commands ---

function update(helper) {
  const ids = parseList(helper, fs.readFileSync(0, 'utf8'));
  if (!ids.length) process.exit(1); // signed out, offline or a new output format: keep the old list
  const old = readCache(helper);
  const oldTop = ranked(helper, old)[0];
  // agy has been seen to answer with a short built-in list; an older set must not replace a newer one.
  if (oldTop && ranked(helper, ids.map((id) => ({ id, seen: 0 })))[0].version < oldTop.version) process.exit(1);
  const known = new Map(old.map((e) => [e.id, e.seen]));
  const fresh = old.length ? ids.filter((id) => !known.has(id)) : [];
  writeRows(`models-${helper}`, ids.map((id) => [id, known.has(id) ? known.get(id) : (old.length ? now() : 0)]));
  if (fresh.length) console.log(fresh.join('\n'));
}

function brief() {
  const parts = HELPERS.map((h) => `${h} ${models(h)[0].base}`);
  const week = now() - 7 * 86400;
  const fresh = HELPERS.flatMap((h) => readCache(h).filter((e) => e.seen > week).map((e) => e.id));
  console.log(parts.join(', ') + (fresh.length ? ` | new this week: ${fresh.join(', ')}` : ''));
}

function show() {
  for (const h of HELPERS) {
    const cached = readCache(h);
    const list = models(h);
    console.log(`${h}: newest is ${list[0].base}${cached.length ? '' : ' (built-in: no list read yet, run helper-models --refresh)'}`);
    console.log(`  offered, best first: ${list.map((b) => {
      const efforts = EFFORTS.filter((e) => b.ids[e]);
      return efforts.length ? `${b.base} (${efforts.join('/')})` : b.base;
    }).join(', ')}`);
    for (const m of readMarks().filter((x) => x.helper === h)) {
      console.log(`  set aside: ${m.model} for ${m.task === '*' ? 'everything' : m.task} (${m.why}; again in ${ago(m.until - now())})`);
    }
  }
}

const [cmd, ...a] = process.argv.slice(2);
if (cmd === 'update' && HELPERS.includes(a[0])) update(a[0]);
else if (cmd === 'choose' && HELPERS.includes(a[0])) process.stdout.write(choose(a[0], a[1], Number(a[2]) || 0, a[3] || '').join('\x1f') + '\n');
else if (cmd === 'mark') {
  const [helper, task, model, budget, ...why] = a;
  const marks = readMarks().filter((m) => !(m.helper === helper && m.task === task && m.model === model));
  marks.push({ helper, task, model, budget: Number(budget) || 0, until: now() + MARK_TTL, why: why.join(' '), at: now() });
  writeMarks(marks);
} else if (cmd === 'good') {
  const [helper, task, model] = a;
  writeRows('model-good', [...readRows('model-good').filter(([h, t]) => !(h === helper && t === task)), [helper, task, model]]);
  // It worked, so it is no longer set aside for this task.
  writeMarks(readMarks().filter((m) => !(m.helper === helper && m.task === task && m.model === model)));
} else if (cmd === 'drop') {
  writeRows(`models-${a[0]}`, readCache(a[0]).filter((e) => e.id !== a[1]).map((e) => [e.id, e.seen]));
} else if (cmd === 'show') show();
else if (cmd === 'brief') brief();
else if (cmd === 'reset') writeMarks([]);
else { console.error('usage: helper-models.js update|choose|mark|good|drop|show|brief|reset'); process.exit(2); }
