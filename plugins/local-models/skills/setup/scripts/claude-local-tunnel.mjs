// Starts (or finds) your RPort tunnel to the model server, for claude-local. No AI is involved.
// claude-local runs it as an apra-fleet workflow, so Node doesn't have to be installed. It works in two steps:
//   1. It asks the fleet server on this computer to run step 2, because only the fleet server can fill in the RPort token.
//   2. (--inner) It talks to RPort with that token: it reuses a tunnel that is already open, or starts one.
// It prints "TUNNEL https://server:port" for claude-local. Everything meant for people goes to stderr.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const IDLE_MINUTES = 60, AUTO_CLOSE = '12h'; // a tunnel never stays open longer than this
const VALID = { page: /^(https:\/\/[A-Za-z0-9.-]+|http:\/\/127\.0\.0\.1)(:\d{2,5})?(\/\S*)?$/, tunnel: /^[\w.-]+:\d{2,5}$/, user: /^[\w.@+-]+$/, secret: /^[A-Za-z_]\w*$/ };
const args = process.argv.slice(2), step2 = args[0] === '--inner', MARK = 'claude-local: ';
const stop = (message) => { console.error((step2 ? MARK : '') + message); process.exit(1); };
setTimeout(() => stop('Starting the tunnel took too long.'), 80000).unref();

async function inner([page, tunnel, user]) {
  const token = process.env.RPORT_TOKEN, origin = new URL(page).origin, [client, port] = tunnel.split(':');
  if (!token || token.includes('{{')) stop('The RPort token did not arrive.');
  const api = async (method, where, query = {}) => {
    const url = new URL(`${origin}/api/v1${where}`);
    for (const [k, v] of Object.entries(query)) url.searchParams.set(k, v);
    let r;
    try {
      r = await fetch(url, { method, redirect: 'error', signal: AbortSignal.timeout(20000), headers: { accept: 'application/json', authorization: `Basic ${Buffer.from(`${user}:${token}`).toString('base64')}` } });
    } catch { stop('The RPort server does not answer.'); }
    if (r.status === 401) stop('RPort did not accept your user name and token. The token may have expired.');
    if (r.status === 403) stop('Your RPort token or account is not allowed to do this. Starting a tunnel needs a read+write token and access to the model server.');
    if (r.status === 404) stop('RPort can not find the model server, or it is offline.');
    const body = await r.json().catch(() => ({}));
    if (!r.ok) stop(`RPort refused (HTTP ${r.status}): ${body.errors?.[0]?.title || 'no reason given'}`);
    return body.data;
  };
  // Our model server answers without a key with a plain 401. A tunnel with its own login adds "Basic".
  const usable = async (address) => {
    try {
      const r = await fetch(`${address}/v1/models`, { redirect: 'error', signal: AbortSignal.timeout(6000) });
      return !/^basic/i.test(r.headers.get('www-authenticate') || '');
    } catch { return false; }
  };
  const address = (t) => { const u = new URL(origin); u.port = t.lport; return u.origin; };

  const ip = (await api('GET', '/me/ip'))?.ip;
  if (!/^\d{1,3}(\.\d{1,3}){3}$/.test(ip || '')) stop('RPort tunnels can only be limited to an IPv4 address, and RPort does not see one for you.');
  const mine = (t) => String(t.client_id) === client && String(t.rport) === port && String(t.acl || '').replace(/\/32$/, '') === ip;
  const open = (await api('GET', '/tunnels') || []).filter(mine).map(address);
  const ready = await Promise.all(open.map(usable));
  const found = open.find((_, i) => ready[i]);
  if (found) return console.log(`TUNNEL ${found}`);

  let t = await api('PUT', `/clients/${encodeURIComponent(client)}/tunnels`, {
    remote: `127.0.0.1:${port}`, scheme: 'https', http_proxy: 'true', protocol: 'tcp', acl: `${ip}/32`, check_port: '1',
    'idle-timeout-minutes': IDLE_MINUTES, 'auto-close': AUTO_CLOSE,
  });
  t = t?.tunnel || t;
  if (!t?.lport) stop('RPort started no tunnel.');
  for (let i = 0; i < 5; i++) {
    if (await usable(address(t))) return console.log(`TUNNEL ${address(t)}`);
    await new Promise((r) => setTimeout(r, 1000));
  }
  stop('The tunnel started, but the model server does not answer through it.');
}

async function outer([name = '']) {
  if (!/^[a-z0-9]([a-z0-9._-]*[a-z0-9])?$/.test(name)) stop('Which model? claude-local gives its name.');
  const cfg = Object.fromEntries(fs.readFileSync(path.join(os.homedir(), '.claude-local', 'models', name, 'config'), 'utf8').split(/\r?\n/).filter((l) => l.includes('=')).map((l) => [l.slice(0, l.indexOf('=')), l.slice(l.indexOf('=') + 1).trim()]));
  const { page, tunnel, rport_user: user, secret = '' } = cfg, token = secret || 'RPORT_API_TOKEN';
  // These become part of a command line, so nothing else may get through.
  for (const [k, v] of Object.entries({ page, tunnel, user, secret: token })) if (!VALID[k].test(v || '')) stop(`The ${k} setting is missing or not valid. In your regular Claude Code, run /local-models:setup`);

  const { connectFleet } = await import('@apralabs/apra-fleet-client/server-resolution');
  const { mcpClient } = await connectFleet();
  const call = async (tool, args) => {
    const r = await mcpClient.request('tools/call', { name: tool, arguments: args });
    if (r.structuredContent) return r.structuredContent;
    const text = r.content?.[0]?.text || '';
    try { return JSON.parse(text); } catch { return { text }; }
  };

  const list = await call('credential_store_list', {});
  const saved = (Array.isArray(list) ? list : list.credentials || []).find((s) => s.name === token);
  if (!saved) stop(`Your RPort token is not saved in apra-fleet under the name ${token}. Save it once, in your own terminal:\n  apra-fleet secret --set ${token} --allow`);
  if (saved.network_policy === 'deny') stop(`The secret ${token} is not allowed to be used on the network. If it is your RPort token, allow it:\n  apra-fleet secret --update ${token} --allow`);
  const own = /^apra-fleet(\.exe)?$/i.test(path.basename(process.execPath));
  const bin = (own ? process.execPath : path.join(os.homedir(), '.apra-fleet', 'bin', 'apra-fleet')).replace(/\\/g, '/');
  if (/["'$`]/.test(bin)) stop('The folder of apra-fleet has a character in its name that does not work here.');
  const run = `"${bin}" workflow claude-local-tunnel --inner "${page}" "${tunnel}" "${user}"`;
  const start = async ({ id, powershell }) => {
    // The fleet server puts quotes around the secret itself.
    const command = powershell ? `$env:RPORT_TOKEN={{secret.${token}}}; & ${run}` : `RPORT_TOKEN={{secret.${token}}} ${run}`;
    const r = await call('execute_command', { member_id: id, command, max_total_s: 45 });
    const line = /^TUNNEL https?:\/\/\S+$/m.exec(r.stdout || '');
    if (line) { console.log(line[0]); return true; }
    // Show only step 2's own messages: a raw shell error can repeat the command, with the token in it.
    const said = String(r.stderr || '').split(/\r?\n/).filter((l) => l.startsWith(MARK)).map((l) => l.slice(MARK.length));
    if (said.length) stop(said.join('\n'));
    return /^[\w-]+$/.test(r.code || r.reason || '') ? r.code || r.reason : `exit ${Number(r.exitCode)}`;
  };

  // Listing the members can take 15 seconds, so remember the one that worked.
  const memory = path.join(os.homedir(), '.claude-local', 'member.json');
  let known;
  try { known = JSON.parse(fs.readFileSync(memory, 'utf8')); } catch { /* first time */ }
  if (known?.id && await start(known) === true) return;
  const members = (await call('list_members', { format: 'json' })).members || [];
  const allowed = String(saved.members || '*').split(',').map((s) => s.trim());
  const member = members.find((m) => m.type === 'local' && (allowed.includes('*') || allowed.includes(m.name)));
  if (!member) stop(`apra-fleet has no member on this computer that may use the secret ${token}. Add one with: apra-fleet register-member --help`);
  const { shell } = await call('member_detail', { member_id: member.id, format: 'json' });
  // On Windows, a member without a named shell uses PowerShell.
  const found = { id: member.id, powershell: member.os === 'windows' && shell !== 'gitbash' };
  const result = await start(found);
  if (result !== true) stop(`apra-fleet could not run the tunnel helper (${result}).`);
  fs.writeFileSync(memory, JSON.stringify(found));
}

try {
  if (step2) await inner(args.slice(1)); else await outer(args);
} catch (e) { stop(`Could not start the tunnel through apra-fleet: ${e.message}`); }
process.exit(0);
