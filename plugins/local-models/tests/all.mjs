// Tests for claude-local.sh and claude-local.ps1 against a fake model server on 127.0.0.1 and a fake `claude`.
// The *.test.mjs files run this side by side: one shell and a third of the tests each.
// HOME/USERPROFILE point to a temp folder, so the user's real key, settings and PATH are never touched.
import { test, before, after, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const ONLY = globalThis.ONLY || {};
const SCRIPTS = path.join(path.dirname(fileURLToPath(import.meta.url)), '..', 'skills', 'setup', 'scripts');
const IS_WIN = process.platform === 'win32';
const KEY = 'test-key-123456';
const OS = IS_WIN ? 'windows' : 'linux';
const bashExe = !IS_WIN ? 'bash' : ([process.env.ProgramFiles, process.env.LOCALAPPDATA && path.join(process.env.LOCALAPPDATA, 'Programs')]
  .filter(Boolean).map((b) => path.join(b, 'Git', 'bin', 'bash.exe')).find((p) => fs.existsSync(p)) || 'bash');

let tmp, home, bin, server, port, status, seen, tunnelLogin, rport;
const TOKEN = 'rport-token-5678';
const CLIENT = 'client-1';

before(async () => {
  tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'claude local '));
  server = http.createServer((q, r) => {
    if (q.url.startsWith('/api/v1/')) { // the same port also plays the RPort server
      const u = new URL(q.url, 'http://x'), where = u.pathname.slice(7);
      rport.calls.push(`${q.method} ${where}`);
      if (q.headers.authorization !== `Basic ${Buffer.from(`ann:${TOKEN}`).toString('base64')}`) return r.writeHead(401).end('{}');
      const tunnel = { client_id: CLIENT, rport: '30000', lport: String(port), acl: '198.51.100.7' };
      if (where === '/me/ip') return r.end('{"data":{"ip":"198.51.100.7"}}');
      if (where === '/tunnels') return r.end(JSON.stringify({ data: rport.open.map((o) => ({ ...tunnel, ...o })) }));
      if (q.method === 'PUT' && where === `/clients/${CLIENT}/tunnels`) { rport.created = Object.fromEntries(u.searchParams); return r.end(JSON.stringify({ data: tunnel })); }
      return r.writeHead(404).end('{}');
    }
    seen.push(q.headers.authorization);
    if (tunnelLogin) return r.writeHead(401, { 'WWW-Authenticate': 'Basic realm="restricted", charset="UTF-8"' }).end('unauthorized');
    r.writeHead(status || (q.headers.authorization === `Bearer ${KEY}` ? 200 : 401)).end('{}');
  });
  await new Promise((ok) => server.listen(0, '127.0.0.1', ok));
  port = server.address().port;
});
after(() => { server.closeAllConnections?.(); server.close(); fs.rmSync(tmp, { recursive: true, force: true }); });
beforeEach(() => {
  status = 0; seen = []; tunnelLogin = false; rport = { open: [], calls: [], created: null };
  home = fs.mkdtempSync(path.join(tmp, 'home '));
  bin = path.join(home, '.local', 'bin');
  fs.mkdirSync(bin, { recursive: true });
  const vars = ['ANTHROPIC_BASE_URL', 'ANTHROPIC_AUTH_TOKEN', 'ANTHROPIC_API_KEY', 'ANTHROPIC_DEFAULT_OPUS_MODEL', 'ANTHROPIC_DEFAULT_HAIKU_MODEL', 'CLAUDE_CODE_AUTO_COMPACT_WINDOW'];
  fs.writeFileSync(path.join(bin, 'claude'), `#!/usr/bin/env bash\n${vars.map((v) => `echo "${v}=[$${v}]"`).join('\n')}\n[ "$1" = --settings ] && cat "$2"\nprintf 'ARG<%s>\\n' "$@"\n`, { mode: 0o755 });
  if (IS_WIN) fs.writeFileSync(path.join(bin, 'claude.cmd'), `@echo off\r\n${vars.map((v) => `echo ${v}=[%${v}%]`).join('\r\n')}\r\nif "%1"=="--settings" type %2\r\necho ARGS %*\r\n`);
});

const SHELLS = {
  bash: (args) => [bashExe, [path.join(SCRIPTS, 'claude-local.sh').replace(/\\/g, '/'), ...args]],
  ...(IS_WIN && { powershell: (args) => ['powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(SCRIPTS, 'claude-local.ps1'), ...args]] }),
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
    p.on('error', (e) => { clearTimeout(limit); fail(e); });
    // A command that hangs must fail its own test and show how far it came, not stall the whole run.
    const limit = setTimeout(() => { p.kill('SIGKILL'); for (const s of p.stdio) s.destroy(); fail(new Error(`no end after 60 s: ${args.join(' ')}\n${out}`)); }, 60000);
    p.on('close', (code) => { clearTimeout(limit); ok({ code, out }); });
    p.stdin.on('error', () => {});
    p.stdin.end(input);
  });
}
const file = (...p) => path.join(home, ...p);
const M = ['.claude-local', 'models', 'm1'];
const config = (o) => {
  fs.mkdirSync(file(...M), { recursive: true });
  fs.writeFileSync(file('.claude-local', 'default'), 'm1\n');
  const c = { url: '', page: '', model: 'm1', context: '400000', ...o };
  fs.writeFileSync(file(...M, 'config'), Object.entries(c).map(([k, v]) => `${k}=${v}\n`).join(''));
};
const saveKey = (k = KEY) => { fs.mkdirSync(file(...M), { recursive: true }); fs.writeFileSync(file(...M, 'key'), k); };

for (const shell of Object.keys(SHELLS).filter((s) => s === ONLY.shell)) {
  let count = 0;
  const t = (name, fn) => { if (count++ % 3 === ONLY.part) test(`${shell}: ${name}`, fn); };

  t('install saves settings, keeps them on a second run and copies the command', async () => {
    let r = await run(shell, ['--install', 'page=https://host.example/x', 'model=m1', 'context=400000']);
    assert.equal(r.code, 0, r.out);
    r = await run(shell, ['--install']);
    assert.equal(r.code, 0, r.out);
    assert.equal(fs.readFileSync(file(...M, 'config'), 'utf8'), 'url=\npage=https://host.example/x\nmodel=m1\ncontext=400000\ntunnel=\nrport_user=\nsecret=\ntrusted=\n');
    assert.ok(fs.existsSync(path.join(bin, 'claude-local')));
    if (shell === 'powershell') assert.ok(fs.existsSync(path.join(bin, 'claude-local.cmd')));
    assert.doesNotMatch(r.out, /NOT ON PATH/);
  });

  t('install refuses unknown or malformed settings', async () => {
    for (const bad of ['page=http://host.example', 'model=a;b', 'context=lots', 'key=abc', 'tunnel=abc', 'tunnel=a b:30000', 'rport_user=a"b', 'secret=A-B', 'name=Up', 'name=../x', 'name=a.', 'url=http://host.example', 'trusted=x', 'url=https://a/b']) {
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
    fs.rmSync(file('.claude-local'), { recursive: true });
    assert.match((await run(shell, [])).out, /\/local-models:setup/);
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

  t('pins the server, key and provider in a settings file for Claude Code', async () => {
    const key = 'test-"quoted"\\\\key'; // must survive as JSON
    config({ url: `http://127.0.0.1:${port}` }); saveKey(key); status = 200;
    const r = await run(shell, ['-p', 'say hi']);
    assert.equal(r.code, 0, r.out);
    const passed = JSON.parse(r.out.split(/\r?\n/).find((l) => l.startsWith('{')));
    const saved = file(...M, 'settings.json');
    assert.deepEqual(passed, JSON.parse(fs.readFileSync(saved, 'utf8')));
    assert.equal(passed.apiKeyHelper, '');
    const off = ['ANTHROPIC_API_KEY', 'ANTHROPIC_CUSTOM_HEADERS', 'CLAUDE_CODE_OAUTH_TOKEN', ...['ANTHROPIC_AWS', 'ANTHROPIC_GOOGLE_CLOUD', 'BEDROCK', 'FOUNDRY', 'GATEWAY_AUTH', 'MANTLE', 'VERTEX'].map((v) => `CLAUDE_CODE_USE_${v}`)];
    assert.deepEqual(passed.env, {
      ...Object.fromEntries(off.map((v) => [v, ''])),
      ANTHROPIC_BASE_URL: `http://127.0.0.1:${port}`, ANTHROPIC_AUTH_TOKEN: key,
      ANTHROPIC_DEFAULT_OPUS_MODEL: 'm1[1m]', ANTHROPIC_DEFAULT_SONNET_MODEL: 'm1[1m]', ANTHROPIC_DEFAULT_HAIKU_MODEL: 'm1',
      CLAUDE_CODE_AUTO_COMPACT_WINDOW: '320000', CLAUDE_CODE_ATTRIBUTION_HEADER: '0',
    });
    assert.deepEqual(fs.readdirSync(file(...M)).sort(), ['config', 'key', 'settings.json']);
    if (!IS_WIN) assert.equal(fs.statSync(saved).mode & 0o777, 0o600);
  });

  t('does not start without a usable key, even if the server accepts everything', async () => {
    status = 200;
    for (const bad of [null, '', '  \r\n', 'short']) {
      config({ url: `http://127.0.0.1:${port}` }); if (bad !== null) saveKey(bad);
      const r = await run(shell, ['-p', 'hi']);
      assert.match(r.out, /paste your API key/i, `key ${JSON.stringify(bad)}, exit ${r.code}: ${r.out}`);
      assert.equal(r.code, 1);
      assert.doesNotMatch(r.out, /ANTHROPIC_AUTH_TOKEN=|No such file/);
      assert.equal(seen.length, 0);
    }
  });

  t('refuses a second --settings', async () => {
    config({ url: `http://127.0.0.1:${port}` }); saveKey();
    for (const args of [['--settings', 'x.json'], ['-p', 'hi', '--settings=x.json']]) {
      const r = await run(shell, args);
      assert.equal(r.code, 1);
      assert.match(r.out, /own --settings file/);
    }
  });

  t('a closed tunnel asks again and accepts just the new port', async () => {
    config({ url: 'http://127.0.0.1:9' }); saveKey();
    const r = await run(shell, [], { input: `${port}\n` });
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /No usable answer/);
    assert.match(fs.readFileSync(file(...M, 'config'), 'utf8'), new RegExp(`^url=http://127\\.0\\.0\\.1:${port}$`, 'm'));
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

  t('says when the tunnel itself wants a login, and keeps the key', async () => {
    config({ url: `http://127.0.0.1:${port}` }); saveKey(); tunnelLogin = true;
    let r = await run(shell, [], { input: 'nonsense\n' });
    assert.notEqual(r.code, 0);
    assert.match(r.out, /its own username and password/);
    assert.match(r.out, /not a tunnel address/); // it asked for another address
    assert.doesNotMatch(r.out, /not accepted|ANTHROPIC_AUTH_TOKEN=/);
    assert.equal(fs.readFileSync(file(...M, 'key'), 'utf8'), KEY);
    r = await run(shell, ['--status']);
    assert.equal(r.code, 1);
    assert.match(r.out, /connection: .*its own username and password/);
  });

  // A fake apra-fleet: runs the installed helper, and fills in the secret as the fleet server does.
  const fleet = (secrets, members = [{ id: 'far', name: 'far', type: 'remote' }, { id: 'other', name: 'other', type: 'local', os: OS }, { id: 'me', name: 'me', type: 'local', os: OS }]) => {
    const mod = file('.apra-fleet', 'node_modules', '@apralabs', 'apra-fleet-client');
    for (const d of [mod, file('.apra-fleet', 'bin')]) fs.mkdirSync(d, { recursive: true });
    fs.writeFileSync(path.join(mod, 'package.json'), '{"name":"@apralabs/apra-fleet-client","type":"module","exports":{"./server-resolution":"./s.mjs"}}');
    fs.writeFileSync(path.join(mod, 's.mjs'), `import { spawnSync } from 'node:child_process'; import fs from 'node:fs';
      const secrets = ${JSON.stringify(secrets)}, members = ${JSON.stringify(members)}, ps = ${shell === 'powershell'};
      export const connectFleet = async () => ({ mcpClient: { request: async (_, { name, arguments: a }) => {
        const text = (o) => ({ content: [{ type: 'text', text: JSON.stringify(o) }] });
        if (name === 'credential_store_list') return text(secrets.map(({ value, ...s }) => s));
        if (name === 'list_members') { fs.appendFileSync(${JSON.stringify(file('fleet.log'))}, 'list\\n'); return text({ members }); }
        if (name === 'member_detail') return text(${IS_WIN} && !ps ? { shell: 'gitbash' } : {});
        fs.appendFileSync(${JSON.stringify(file('fleet.log'))}, a.member_id + ' ' + a.command + '\\n');
        if (!members.some((m) => m.id === a.member_id)) return { isError: true, structuredContent: { isError: true, exitCode: -1, reason: 'member_not_found', stdout: '', stderr: '' } };
        const command = a.command.replace(/\\{\\{secret\\.(\\w+)\\}\\}/g, (m, n) => secrets.find((s) => s.name === n)?.value.replace(/^.*$/, "'$&'") ?? m); // quoted, as the fleet server does
        if (secrets[0].broken) return { structuredContent: { exitCode: 1, stdout: '', stderr: 'not recognized: ' + command } };
        const r = ps ? spawnSync('powershell', ['-NoProfile', '-Command', command], { encoding: 'utf8' }) : spawnSync(${JSON.stringify(bashExe)}, ['-c', command], { encoding: 'utf8' });
        return { structuredContent: { exitCode: r.status, stdout: r.stdout, stderr: r.stderr } };
      } } });`);
    const main = file('.apra-fleet', 'workflows', 'claude-local-tunnel', 'main.mjs');
    if (shell === 'powershell') for (const d of [bin, file('.apra-fleet', 'bin')]) fs.writeFileSync(path.join(d, 'apra-fleet.cmd'), `@"${process.execPath}" "${main}" %3 %4 %5 %6\r\n`);
    else fs.writeFileSync(file('.apra-fleet', 'bin', 'apra-fleet'), `#!/usr/bin/env bash\nshift 2\nexec "${process.execPath.replace(/\\/g, '/')}" "${main.replace(/\\/g, '/')}" "$@"\n`, { mode: 0o755 });
  };
  const secret = (o) => ({ name: 'RPORT_API_TOKEN', value: TOKEN, network_policy: 'allow', members: 'me', ...o });
  const useTunnel = (more) => config({ url: 'http://127.0.0.1:9', page: `http://127.0.0.1:${port}/x`, tunnel: `${CLIENT}:30000`, rport_user: 'ann', secret: '', ...more });
  const setup = async (secrets) => {
    fleet(secrets); saveKey(); useTunnel();
    const r = await run(shell, ['--install']);
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /starts automatically/);
  };

  t('starts a closed tunnel through apra-fleet and never shows the token', async () => {
    await setup([secret()]);
    const r = await run(shell, ['--continue']);
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /Starting your tunnel/);
    assert.ok(r.out.includes(`ANTHROPIC_BASE_URL=[http://127.0.0.1:${port}]`), r.out);
    assert.match(r.out, /--continue/);
    assert.doesNotMatch(r.out, /Paste/);
    assert.deepEqual(rport.created, { remote: '127.0.0.1:30000', scheme: 'https', http_proxy: 'true', protocol: 'tcp', acl: '198.51.100.7/32', check_port: '1', 'idle-timeout-minutes': '60', 'auto-close': '12h' });
    const log = fs.readFileSync(file('fleet.log'), 'utf8');
    assert.match(log, /^list\nme .*\{\{secret\.RPORT_API_TOKEN\}\}/);
    assert.ok(!(r.out + log).includes(TOKEN));
    rport.calls = [];
    assert.equal((await run(shell, [])).code, 0);
    assert.deepEqual(rport.calls, [], 'a working tunnel is left alone');
  });

  t('reuses only a tunnel of your own that is still open', async () => {
    await setup([secret()]);
    rport.open = [{ lport: '9' }, { acl: '203.0.113.9' }, { client_id: 'x' }, { rport: '22' }];
    let r = await run(shell, []);
    assert.equal(r.code, 0, r.out);
    assert.ok(rport.created);
    useTunnel();
    rport.created = null; rport.open.push({});
    r = await run(shell, []);
    assert.equal(r.code, 0, r.out);
    assert.equal(rport.created, null);
    const listed = () => fs.readFileSync(file('fleet.log'), 'utf8').match(/^list$/gm).length;
    assert.equal(listed(), 1, 'the member is remembered');
    const memory = file('.claude-local', 'member.json');
    fs.writeFileSync(memory, '{"id":"gone","powershell":false}'); useTunnel();
    r = await run(shell, []);
    assert.equal(r.code, 0, r.out);
    assert.equal(listed(), 2, 'and looked up again when it is gone');
    assert.equal(JSON.parse(fs.readFileSync(memory, 'utf8')).id, 'me');
  });

  t('names the secret it expects, and falls back to asking', async () => {
    const cases = [
      [[secret({ name: 'MY_TOKEN' })], {}, /under the name RPORT_API_TOKEN[\s\S]*secret --set RPORT_API_TOKEN/],
      [[secret()], { secret: 'RPORT_LAB' }, /secret --set RPORT_LAB/],
      [[secret({ network_policy: 'deny' })], {}, /secret --update RPORT_API_TOKEN --allow/],
      [[secret({ members: 'far' })], {}, /no member on this computer/],
      [[secret({ broken: true })], {}, /could not run the tunnel helper \(exit 1\)/],
      [[secret({ value: 'expired' })], {}, /did not accept your user name and token/],
    ];
    await setup([]);
    for (const [secrets, more, message] of cases) {
      fleet(secrets); useTunnel(more);
      const r = await run(shell, [], { input: `${port}\n` });
      assert.match(r.out, message);
      assert.ok(!r.out.includes(TOKEN));
      assert.match(r.out, /Start your tunnel to the model server/);
      assert.equal(r.code, 0, r.out);
      assert.equal(rport.created, null);
    }
    fleet([secret({ name: 'RPORT_LAB', members: '*' })]); useTunnel({ secret: 'RPORT_LAB' });
    assert.equal((await run(shell, [])).code, 0);
    assert.ok(rport.created);
  });

  t('several models: each has its own settings and key, and one is the default', async () => {
    const at = `http://127.0.0.1:${port}`;
    let r = await run(shell, ['--install', 'model=Org/Big_Model:8B', `url=${at}`]);
    assert.match(r.out, /'big_model-8b' is ready to use: claude-local\r?\n/);
    r = await run(shell, ['--install', 'name=two', 'model=m2', 'context=100000', `url=${at}`]);
    assert.match(r.out, /claude-local --use two/);
    r = await run(shell, ['--install', 'model=m2', 'context=150000']); // the same model again: no third entry
    assert.deepEqual(fs.readdirSync(file('.claude-local', 'models')).sort(), ['big_model-8b', 'two']);
    fs.writeFileSync(file('.claude-local', 'models', 'two', 'key'), KEY);
    fs.writeFileSync(file('.claude-local', 'models', 'big_model-8b', 'key'), 'other-key-0000');
    r = await run(shell, ['--use', 'two', '-p', 'say hi']);
    assert.equal(r.code, 0, r.out);
    for (const s of ['ANTHROPIC_DEFAULT_OPUS_MODEL=[m2]', `ANTHROPIC_AUTH_TOKEN=[${KEY}]`, 'CLAUDE_CODE_AUTO_COMPACT_WINDOW=[120000]', 'say hi']) assert.ok(r.out.includes(s), r.out);
    assert.doesNotMatch(r.out, /--use/);
    assert.deepEqual(seen, [`Bearer ${KEY}`]);
    r = await run(shell, ['--status']);
    assert.match(r.out, /name: +big_model-8b[\s\S]*Org\/Big_Model:8B[\s\S]*not accepted/);
    r = await run(shell, ['--use', 'two', '--status']);
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /tunnel: +none set up/);
    assert.match((await run(shell, ['--list'])).out, /\* big_model-8b[\s\S]*  two  \(m2\)/);
    assert.equal((await run(shell, ['--default', 'two'])).code, 0);
    assert.match((await run(shell, ['--status'])).out, /name: +two/);
    for (const bad of [['--use', 'nope'], ['--use'], ['--use', '../two'], ['--default', 'nope']]) {
      r = await run(shell, bad);
      assert.equal(r.code, 1);
      assert.match(r.out, /no model called[\s\S]*big_model-8b two/);
    }
    assert.match((await run(shell, ['-p', 'hi', '--use', 'two'])).out, /Put --use NAME first/);
  });

  t('takes over the settings and key of claude-qwen once, and leaves them in place', async () => {
    const old = `url=http://127.0.0.1:${port}\npage=\nmodel=q1\ncontext=400000\n`;
    fs.mkdirSync(file('.claude-qwen')); fs.writeFileSync(file('.claude-qwen', 'config'), old); fs.writeFileSync(file('.qwen-key'), KEY);
    let r = await run(shell, ['--install', 'name=qwen', 'model=q1', 'context=300000']);
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /Copied your claude-qwen settings/);
    assert.ok(!r.out.includes(KEY));
    if (!IS_WIN) assert.equal(fs.statSync(file('.claude-local', 'models', 'qwen', 'key')).mode & 0o777, 0o600);
    r = await run(shell, []);
    assert.equal(r.code, 0, r.out);
    assert.ok(r.out.includes(`ANTHROPIC_AUTH_TOKEN=[${KEY}]`));
    assert.match(r.out, /WINDOW=\[240000\]/);
    r = await run(shell, ['--install', 'model=other']);
    assert.doesNotMatch(r.out, /Copied/);
    assert.deepEqual(fs.readdirSync(file('.claude-local', 'models')).sort(), ['other', 'qwen']);
    assert.equal(fs.readFileSync(file('.claude-qwen', 'config'), 'utf8'), old);
    fs.rmSync(file('.claude-local'), { recursive: true });
    await run(shell, ['--install', 'model=other']); // the setup line is for another model: keep both apart
    assert.deepEqual(fs.readdirSync(file('.claude-local', 'models')).sort(), ['other', 'q1']);
    assert.ok(!fs.existsSync(file('.claude-local', 'models', 'other', 'key')));
  });

  t('a new setup line can not send a saved key to another server without a yes', async () => {
    config({ url: 'https://host.example:1', page: 'https://host.example/x', trusted: 'host.example' }); saveKey();
    let r = await run(shell, ['--install', `url=http://127.0.0.1:${port}`]);
    assert.equal(r.code, 0, r.out);
    assert.match((await run(shell, ['--status'])).out, /new for your key/);
    r = await run(shell, [], { input: 'n\n' });
    assert.match(r.out, /different server \(127\.0\.0\.1, not host\.example\)/);
    assert.notEqual(r.code, 0);
    assert.equal(seen.length, 0);
    r = await run(shell, [], { input: 'y\n' });
    assert.equal(r.code, 0, r.out);
    assert.doesNotMatch((await run(shell, [])).out, /different server/);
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

if (ONLY.shell === 'bash' && ONLY.part === 0) test('bash: a new key replaces a rejected one', async () => {
  config({ url: `http://127.0.0.1:${port}` }); saveKey('wrong-key-9999');
  const r = await run('bash', [], { input: `${KEY}\n` });
  assert.equal(r.code, 0, r.out);
  assert.match(r.out, /not accepted/);
  assert.equal(fs.readFileSync(file(...M, 'key'), 'utf8'), KEY);
  if (!IS_WIN) assert.equal(fs.statSync(file(...M, 'key')).mode & 0o777, 0o600);
});
