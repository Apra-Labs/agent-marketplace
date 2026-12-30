// Tests for claude-qwen.sh and claude-qwen.ps1 against a fake model server on 127.0.0.1 and a fake `claude`.
// HOME/USERPROFILE point to a temp folder, so the user's real key, settings and PATH are never touched.
import { test, before, after, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const SCRIPTS = path.join(path.dirname(fileURLToPath(import.meta.url)), '..', 'skills', 'setup', 'scripts');
const IS_WIN = process.platform === 'win32';
const KEY = 'test-key-123456';
const bashExe = !IS_WIN ? 'bash' : ([process.env.ProgramFiles, process.env.LOCALAPPDATA && path.join(process.env.LOCALAPPDATA, 'Programs')]
  .filter(Boolean).map((b) => path.join(b, 'Git', 'bin', 'bash.exe')).find((p) => fs.existsSync(p)) || 'bash');

let tmp, home, bin, server, port, status, seen;

before(async () => {
  tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'claude qwen '));
  server = http.createServer((q, r) => {
    seen.push(q.headers.authorization);
    r.writeHead(status || (q.headers.authorization === `Bearer ${KEY}` ? 200 : 401)).end('{}');
  });
  await new Promise((ok) => server.listen(0, '127.0.0.1', ok));
  port = server.address().port;
});
after(() => { server.closeAllConnections?.(); server.close(); fs.rmSync(tmp, { recursive: true, force: true }); });
beforeEach(() => {
  status = 0; seen = [];
  home = fs.mkdtempSync(path.join(tmp, 'home '));
  bin = path.join(home, '.local', 'bin');
  fs.mkdirSync(bin, { recursive: true });
  const vars = ['ANTHROPIC_BASE_URL', 'ANTHROPIC_AUTH_TOKEN', 'ANTHROPIC_API_KEY', 'ANTHROPIC_DEFAULT_OPUS_MODEL', 'ANTHROPIC_DEFAULT_HAIKU_MODEL', 'CLAUDE_CODE_AUTO_COMPACT_WINDOW'];
  fs.writeFileSync(path.join(bin, 'claude'), `#!/usr/bin/env bash\n${vars.map((v) => `echo "${v}=[$${v}]"`).join('\n')}\nprintf 'ARG<%s>\\n' "$@"\n`, { mode: 0o755 });
  if (IS_WIN) fs.writeFileSync(path.join(bin, 'claude.cmd'), `@echo off\r\n${vars.map((v) => `echo ${v}=[%${v}%]`).join('\r\n')}\r\necho ARGS %*\r\n`);
});

const SHELLS = {
  bash: (args) => [bashExe, [path.join(SCRIPTS, 'claude-qwen.sh').replace(/\\/g, '/'), ...args]],
  ...(IS_WIN && { powershell: (args) => ['powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(SCRIPTS, 'claude-qwen.ps1'), ...args]] }),
};

function run(shell, args, { input = '', env: extra = {}, onPath = true } = {}) {
  const env = { ...process.env };
  for (const k of Object.keys(env)) if (/^(CLAUDE|ANTHROPIC)/i.test(k)) delete env[k];
  const pathKey = Object.keys(env).find((k) => k.toLowerCase() === 'path') || 'PATH';
  if (onPath) env[pathKey] = bin + path.delimiter + env[pathKey];
  Object.assign(env, { HOME: home, USERPROFILE: home, SHELL: '/bin/bash' }, extra);
  const [cmd, argv] = SHELLS[shell](args);
  return new Promise((ok, fail) => {
    const p = spawn(cmd, argv, { env, cwd: home });
    let out = '';
    p.stdout.on('data', (d) => { out += d; });
    p.stderr.on('data', (d) => { out += d; });
    p.on('error', fail);
    p.on('close', (code) => ok({ code, out }));
    p.stdin.on('error', () => {});
    p.stdin.end(input);
  });
}
const file = (...p) => path.join(home, ...p);
const config = (o) => {
  fs.mkdirSync(file('.claude-qwen'), { recursive: true });
  const c = { url: '', page: '', model: 'm1', context: '400000', ...o };
  fs.writeFileSync(file('.claude-qwen', 'config'), Object.entries(c).map(([k, v]) => `${k}=${v}\n`).join(''));
};
const saveKey = (k = KEY) => fs.writeFileSync(file('.qwen-key'), k);

for (const shell of Object.keys(SHELLS)) {
  const t = (name, fn) => test(`${shell}: ${name}`, fn);

  t('install saves settings, keeps them on a second run and copies the command', async () => {
    let r = await run(shell, ['--install', 'page=https://host.example/x', 'model=m1', 'context=400000']);
    assert.equal(r.code, 0, r.out);
    r = await run(shell, ['--install']);
    assert.equal(r.code, 0, r.out);
    assert.equal(fs.readFileSync(file('.claude-qwen', 'config'), 'utf8'), 'url=\npage=https://host.example/x\nmodel=m1\ncontext=400000\n');
    assert.ok(fs.existsSync(path.join(bin, 'claude-qwen')));
    if (shell === 'powershell') assert.ok(fs.existsSync(path.join(bin, 'claude-qwen.cmd')));
    assert.doesNotMatch(r.out, /NOT ON PATH/);
  });

  t('install refuses unknown or malformed settings', async () => {
    for (const bad of ['page=http://host.example', 'model=a;b', 'context=lots', 'key=abc']) {
      const r = await run(shell, ['--install', bad]);
      assert.equal(r.code, 1, bad);
      assert.match(r.out, /Not a valid setting/);
    }
  });

  t('install reports a missing PATH entry and changes nothing without --add-path', async () => {
    const r = await run(shell, ['--install', 'model=m1'], { onPath: false });
    assert.match(r.out, /NOT ON PATH/);
    assert.ok(!fs.existsSync(file('.bashrc')));
  });

  t('refuses to run inside Claude or without a model', async () => {
    config({});
    assert.match((await run(shell, [], { env: { CLAUDECODE: '1' } })).out, /another Claude session/);
    config({ model: '' });
    assert.match((await run(shell, [])).out, /\/run-qwen:setup/);
    assert.equal(seen.length, 0);
  });

  t('asks for the address, rejects bad ones, starts Claude and remembers it', async () => {
    config({}); saveKey();
    const env = { ANTHROPIC_API_KEY: 'personal', ANTHROPIC_BASE_URL: 'https://elsewhere.example' };
    let r = await run(shell, ['-p', 'say hi'], { input: `http://host.example:1234\nnonsense\nhttp://127.0.0.1:${port}/usage\n`, env });
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /not encrypted/);
    assert.match(r.out, /not a tunnel address/);
    for (const s of [`ANTHROPIC_BASE_URL=[http://127.0.0.1:${port}]`, `ANTHROPIC_AUTH_TOKEN=[${KEY}]`, 'ANTHROPIC_API_KEY=[]', 'ANTHROPIC_DEFAULT_OPUS_MODEL=[m1[1m]]', 'ANTHROPIC_DEFAULT_HAIKU_MODEL=[m1]', 'CLAUDE_CODE_AUTO_COMPACT_WINDOW=[320000]', 'say hi']) assert.ok(r.out.includes(s), `${s}\n${r.out}`);
    r = await run(shell, []);
    assert.equal(r.code, 0, r.out);
    assert.doesNotMatch(r.out, /Paste/);
  });

  t('a closed tunnel asks again and accepts just the new port', async () => {
    config({ url: 'http://127.0.0.1:9' }); saveKey();
    const r = await run(shell, [], { input: `${port}\n` });
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /No usable answer/);
    assert.match(fs.readFileSync(file('.claude-qwen', 'config'), 'utf8'), new RegExp(`^url=http://127\\.0\\.0\\.1:${port}$`, 'm'));
  });

  t('does not send the key to a different server without a yes', async () => {
    config({ page: 'https://host.example/x' }); saveKey();
    let r = await run(shell, [], { input: `http://127.0.0.1:${port}\nn\n` });
    assert.match(r.out, /different server/);
    assert.notEqual(r.code, 0);
    assert.equal(seen.length, 0);
    r = await run(shell, [], { input: `http://127.0.0.1:${port}\ny\n` });
    assert.equal(r.code, 0, r.out);
  });

  t('stops when the model server is restarting', async () => {
    config({ url: `http://127.0.0.1:${port}` }); saveKey(); status = 502;
    const r = await run(shell, []);
    assert.equal(r.code, 1);
    assert.match(r.out, /restarting/);
  });

  t('--status reports the state, works inside Claude and never prints the key', async () => {
    const env = { CLAUDECODE: '1' };
    config({ url: `http://127.0.0.1:${port}` });
    let r = await run(shell, ['--status'], { env });
    assert.equal(r.code, 1);
    assert.match(r.out, /key: +not saved/);
    saveKey();
    r = await run(shell, ['--status'], { env });
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /connection: ready/);
    assert.ok(!r.out.includes(KEY));
    saveKey('wrong-key-9999');
    r = await run(shell, ['--status'], { env });
    assert.match(r.out, /key not accepted/);
    assert.ok(!r.out.includes('wrong-key-9999'));
  });
}

test('bash: a new key replaces a rejected one', async () => {
  config({ url: `http://127.0.0.1:${port}` }); saveKey('wrong-key-9999');
  const r = await run('bash', [], { input: `${KEY}\n` });
  assert.equal(r.code, 0, r.out);
  assert.match(r.out, /not accepted/);
  assert.equal(fs.readFileSync(file('.qwen-key'), 'utf8'), KEY);
  if (!IS_WIN) assert.equal(fs.statSync(file('.qwen-key')).mode & 0o777, 0o600);
});
