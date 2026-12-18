// ============================================================
//  ALOOZ HOSTING - Discord Bot + Cloudflare API
// ============================================================

require('dotenv').config();
const {
  Client, GatewayIntentBits, SlashCommandBuilder,
  REST, Routes, EmbedBuilder
} = require('discord.js');
const axios = require('axios');
const fs = require('fs');
const path = require('path');

const client = new Client({ intents: [GatewayIntentBits.Guilds] });

const CF_API = 'https://api.cloudflare.com/client/v4';
const CF_TOKEN = process.env.CF_API_TOKEN;
const OWNER_ID = process.env.OWNER_ID;

const DATA_DIR = path.join(__dirname, 'data');
if (!fs.existsSync(DATA_DIR)) fs.mkdirSync(DATA_DIR);
const SUB_FILE = path.join(DATA_DIR, 'subdomains.json');
const LOG_FILE = path.join(DATA_DIR, 'logs.json');
const DOMAIN_FILE = path.join(DATA_DIR, 'main_domains.txt');

const loadJSON = (f, def) => fs.existsSync(f) ? JSON.parse(fs.readFileSync(f, 'utf8')) : def;
const saveJSON = (f, d) => fs.writeFileSync(f, JSON.stringify(d, null, 2));

const logAction = (msg) => {
  const logs = loadJSON(LOG_FILE, []);
  logs.push({ time: new Date().toISOString(), msg });
  saveJSON(LOG_FILE, logs.slice(-500));
};

// ========== Cloudflare Helpers ==========
async function cfRequest(method, endpoint, data = null) {
  try {
    const res = await axios({
      method,
      url: `${CF_API}${endpoint}`,
      headers: {
        Authorization: `Bearer ${CF_TOKEN}`,
        'Content-Type': 'application/json'
      },
      data
    });
    return res.data;
  } catch (err) {
    return { success: false, errors: err.response?.data?.errors || [{ message: err.message }] };
  }
}

async function getZones() {
  const res = await cfRequest('GET', '/zones?per_page=50');
  return res.success ? res.result : [];
}

async function getZoneId(mainDomain) {
  const zones = await getZones();
  const z = zones.find(z => z.name === mainDomain);
  return z ? z.id : null;
}

async function createDnsRecord(mainDomain, subName, type, content, proxied = true) {
  const zoneId = await getZoneId(mainDomain);
  if (!zoneId) return { success: false, errors: [{ message: 'Main domain not found in Cloudflare' }] };
  const isProxiable = ['A', 'AAAA', 'CNAME'].includes(type.toUpperCase());
  return cfRequest('POST', `/zones/${zoneId}/dns_records`, {
    type: type.toUpperCase(),
    name: `${subName}.${mainDomain}`,
    content,
    ttl: 1,
    proxied: isProxiable ? proxied : false
  });
}

async function deleteDnsRecord(mainDomain, recordId) {
  const zoneId = await getZoneId(mainDomain);
  if (!zoneId) return { success: false, errors: [{ message: 'Main domain not found' }] };
  return cfRequest('DELETE', `/zones/${zoneId}/dns_records/${recordId}`);
}

async function listDnsRecords(mainDomain, subName) {
  const zoneId = await getZoneId(mainDomain);
  if (!zoneId) return { success: false, errors: [{ message: 'Main domain not found' }] };
  const res = await cfRequest('GET', `/zones/${zoneId}/dns_records?per_page=100`);
  if (!res.success) return res;
  const filtered = subName
    ? res.result.filter(r => r.name === `${subName}.${mainDomain}` || r.name.startsWith(`${subName}.${mainDomain}`))
    : res.result;
  return { success: true, result: filtered };
}

// ========== Slash Commands ==========
const commands = [
  // ---- USER COMMANDS ----
  new SlashCommandBuilder().setName('my-subdomain').setDescription('View your subdomains'),
  new SlashCommandBuilder().setName('subdomain-connect-to-cloudflare')
    .setDescription('Connect a subdomain to Cloudflare')
    .addStringOption(o => o.setName('domain').setDescription('Main domain').setRequired(true))
    .addStringOption(o => o.setName('subdomain').setDescription('Subdomain prefix').setRequired(true))
    .addStringOption(o => o.setName('content').setDescription('IP or CNAME target').setRequired(true)),
  new SlashCommandBuilder().setName('subdomain-status')
    .setDescription('Check subdomain status')
    .addStringOption(o => o.setName('subdomain').setDescription('Full subdomain (e.g. test.aloooz.bond)').setRequired(true)),
  new SlashCommandBuilder().setName('add-nameservers')
    .setDescription('Add nameservers for a subdomain')
    .addStringOption(o => o.setName('domain').setDescription('Main domain').setRequired(true))
    .addStringOption(o => o.setName('subdomain').setDescription('Subdomain prefix').setRequired(true))
    .addStringOption(o => o.setName('ns1').setDescription('Nameserver 1').setRequired(true))
    .addStringOption(o => o.setName('ns2').setDescription('Nameserver 2').setRequired(true)),
  new SlashCommandBuilder().setName('add-dns')
    .setDescription('Add a DNS record')
    .addStringOption(o => o.setName('domain').setDescription('Main domain').setRequired(true))
    .addStringOption(o => o.setName('subdomain').setDescription('Subdomain prefix').setRequired(true))
    .addStringOption(o => o.setName('type').setDescription('A / AAAA / CNAME / TXT').setRequired(true))
    .addStringOption(o => o.setName('content').setDescription('IP or target').setRequired(true)),
  new SlashCommandBuilder().setName('remove-nameservers')
    .setDescription('Remove nameservers from a subdomain')
    .addStringOption(o => o.setName('domain').setDescription('Main domain').setRequired(true))
    .addStringOption(o => o.setName('subdomain').setDescription('Subdomain prefix').setRequired(true)),
  new SlashCommandBuilder().setName('remove-dns')
    .setDescription('Remove DNS records from a subdomain')
    .addStringOption(o => o.setName('domain').setDescription('Main domain').setRequired(true))
    .addStringOption(o => o.setName('subdomain').setDescription('Subdomain prefix').setRequired(true)),
  new SlashCommandBuilder().setName('help').setDescription('Show user help'),

  // ---- ADMIN COMMANDS ----
  new SlashCommandBuilder().setName('create-subdomain')
    .setDescription('[ADMIN] Create a subdomain for a user')
    .addUserOption(o => o.setName('user').setDescription('Target user').setRequired(true))
    .addStringOption(o => o.setName('domain').setDescription('Main domain').setRequired(true))
    .addStringOption(o => o.setName('subdomain').setDescription('Subdomain prefix').setRequired(true))
    .addStringOption(o => o.setName('type').setDescription('A / AAAA / CNAME').setRequired(true))
    .addStringOption(o => o.setName('content').setDescription('IP or target').setRequired(true)),
  new SlashCommandBuilder().setName('give-subdomain')
    .setDescription('[ADMIN] Assign existing subdomain to a user')
    .addUserOption(o => o.setName('user').setDescription('Target user').setRequired(true))
    .addStringOption(o => o.setName('subdomain').setDescription('Full subdomain').setRequired(true)),
  new SlashCommandBuilder().setName('all-subdomains').setDescription('[ADMIN] List all subdomains'),
  new SlashCommandBuilder().setName('logs-subdomains').setDescription('[ADMIN] View recent logs'),
  new SlashCommandBuilder().setName('status-subdomain')
    .setDescription('[ADMIN] Check any subdomain status')
    .addStringOption(o => o.setName('subdomain').setDescription('Full subdomain').setRequired(true)),
  new SlashCommandBuilder().setName('set-expirey-time-to-subdomain')
    .setDescription('[ADMIN] Set expiry time for a subdomain')
    .addStringOption(o => o.setName('subdomain').setDescription('Full subdomain').setRequired(true))
    .addIntegerOption(o => o.setName('days').setDescription('Days until expiry').setRequired(true)),
  new SlashCommandBuilder().setName('remove-expirey-time-to-subdomain')
    .setDescription('[ADMIN] Remove expiry time')
    .addStringOption(o => o.setName('subdomain').setDescription('Full subdomain').setRequired(true)),
  new SlashCommandBuilder().setName('active-all-subdomains').setDescription('[ADMIN] Activate all subdomains'),
  new SlashCommandBuilder().setName('unactive-all-subdomains').setDescription('[ADMIN] Deactivate all subdomains'),
  new SlashCommandBuilder().setName('add-main-domain')
    .setDescription('[ADMIN] Add a main domain')
    .addStringOption(o => o.setName('domain').setDescription('Domain name').setRequired(true)),
  new SlashCommandBuilder().setName('remove-main-domain')
    .setDescription('[ADMIN] Remove a main domain')
    .addStringOption(o => o.setName('domain').setDescription('Domain name').setRequired(true)),
  new SlashCommandBuilder().setName('domains-info').setDescription('[ADMIN] Show Cloudflare domains info'),
  new SlashCommandBuilder().setName('delete-all-subdomains').setDescription('[ADMIN] Delete all tracked subdomains'),
  new SlashCommandBuilder().setName('delete-subsdomain')
    .setDescription('[ADMIN] Delete a specific subdomain')
    .addStringOption(o => o.setName('subdomain').setDescription('Full subdomain').setRequired(true)),
  new SlashCommandBuilder().setName('help-admin').setDescription('[ADMIN] Show admin help')
].map(c => c.toJSON());

// ========== Interaction Handler ==========
client.on('interactionCreate', async (interaction) => {
  if (!interaction.isChatInputCommand()) return;
  const { commandName } = interaction;
  const isOwner = interaction.user.id === OWNER_ID;

  const adminCommands = [
    'create-subdomain', 'give-subdomain', 'all-subdomains', 'logs-subdomains',
    'status-subdomain', 'set-expirey-time-to-subdomain', 'remove-expirey-time-to-subdomain',
    'active-all-subdomains', 'unactive-all-subdomains', 'add-main-domain', 'remove-main-domain',
    'domains-info', 'delete-all-subdomains', 'delete-subsdomain', 'help-admin'
  ];

  if (adminCommands.includes(commandName) && !isOwner) {
    return interaction.reply({ content: '❌ Only the bot owner can use this command.', ephemeral: true });
  }

  if (!interaction.deferred && !interaction.replied) {
    await interaction.deferReply({ ephemeral: !adminCommands.includes(commandName) }).catch(() => {});
  }

  const subs = loadJSON(SUB_FILE, []);

  // ================= USER COMMANDS =================
  if (commandName === 'my-subdomain') {
    const mine = subs.filter(s => s.ownerId === interaction.user.id);
    const embed = new EmbedBuilder()
      .setTitle('Your Subdomains')
      .setColor(0x00ff99)
      .setDescription(mine.length
        ? mine.map(s => `\`${s.full}\` — ${s.active ? '🟢 Active' : '🔴 Inactive'}`).join('\n')
        : 'You have no subdomains.');
    return interaction.editReply({ embeds: [embed] });
  }

  if (commandName === 'subdomain-connect-to-cloudflare') {
    const domain = interaction.options.getString('domain');
    const sub = interaction.options.getString('subdomain');
    const content = interaction.options.getString('content');
    const res = await createDnsRecord(domain, sub, 'CNAME', content);
    if (res.success) {
      subs.push({
        full: `${sub}.${domain}`,
        ownerId: interaction.user.id,
        active: true,
        expiresAt: null,
        recordId: res.result.id
      });
      saveJSON(SUB_FILE, subs);
      logAction(`User ${interaction.user.tag} connected ${sub}.${domain}`);
      return interaction.editReply(`✅ \`${sub}.${domain}\` connected to Cloudflare.`);
    }
    return interaction.editReply(`❌ Failed: ${JSON.stringify(res.errors)}`);
  }

  if (commandName === 'subdomain-status') {
    const full = interaction.options.getString('subdomain');
    const found = subs.find(s => s.full === full);
    if (!found) return interaction.editReply('❌ Subdomain not found in records.');
    const parts = full.split('.');
    const sub = parts.shift();
    const domain = parts.join('.');
    const rec = await listDnsRecords(domain, sub);
    return interaction.editReply(
      `🔍 \`${full}\` — ${found.active ? 'Active' : 'Inactive'}\n` +
      `Expires: ${found.expiresAt || 'Never'}\n` +
      `DNS Records: ${rec.success ? rec.result.length : 'error'}`
    );
  }

  if (commandName === 'add-nameservers') {
    const domain = interaction.options.getString('domain');
    const sub = interaction.options.getString('subdomain');
    const ns1 = interaction.options.getString('ns1');
    const ns2 = interaction.options.getString('ns2');
    const r1 = await createDnsRecord(domain, sub, 'NS', ns1, false);
    const r2 = await createDnsRecord(domain, sub, 'NS', ns2, false);
    if (r1.success && r2.success) {
      return interaction.editReply(`✅ Nameservers added for \`${sub}.${domain}\`.`);
    }
    return interaction.editReply(`❌ Failed: ${JSON.stringify(r1.errors || r2.errors)}`);
  }

  if (commandName === 'add-dns') {
    const domain = interaction.options.getString('domain');
    const sub = interaction.options.getString('subdomain');
    const type = interaction.options.getString('type').toUpperCase();
    const content = interaction.options.getString('content');
    const res = await createDnsRecord(domain, sub, type, content);
    return interaction.editReply(
      res.success
        ? `✅ DNS added: \`${sub}.${domain}\` → ${type} \`${content}\``
        : `❌ Failed: ${JSON.stringify(res.errors)}`
    );
  }

  if (commandName === 'remove-nameservers' || commandName === 'remove-dns') {
    const domain = interaction.options.getString('domain');
    const sub = interaction.options.getString('subdomain');
    const list = await listDnsRecords(domain, sub);
    if (!list.success) return interaction.editReply(`❌ Error: ${JSON.stringify(list.errors)}`);
    let removed = 0;
    for (const r of list.result) {
      if (commandName === 'remove-nameservers' && r.type !== 'NS') continue;
      const del = await deleteDnsRecord(domain, r.id);
      if (del.success) removed++;
    }
    return interaction.editReply(`✅ Removed ${removed} DNS record(s) for \`${sub}.${domain}\`.`);
  }

  if (commandName === 'help') {
    const embed = new EmbedBuilder()
      .setTitle('Aloooz Hosting — User Commands')
      .setColor(0x00ffff)
      .setDescription(
        '`/my-subdomain` — View your subdomains\n' +
        '`/subdomain-connect-to-cloudflare` — Connect a subdomain\n' +
        '`/subdomain-status` — Check status\n' +
        '`/add-nameservers` — Add NS records\n' +
        '`/add-dns` — Add DNS record\n' +
        '`/remove-nameservers` — Remove NS\n' +
        '`/remove-dns` — Remove DNS\n' +
        '`/help` — This help'
      );
    return interaction.editReply({ embeds: [embed] });
  }

  // ================= ADMIN COMMANDS =================
  if (commandName === 'create-subdomain') {
    const user = interaction.options.getUser('user');
    const domain = interaction.options.getString('domain');
    const sub = interaction.options.getString('subdomain');
    const type = interaction.options.getString('type').toUpperCase();
    const content = interaction.options.getString('content');
    const res = await createDnsRecord(domain, sub, type, content);
    if (res.success) {
      subs.push({
        full: `${sub}.${domain}`,
        ownerId: user.id,
        active: true,
        expiresAt: null,
        recordId: res.result.id
      });
      saveJSON(SUB_FILE, subs);
      logAction(`Admin created ${sub}.${domain} for ${user.tag}`);
      return interaction.editReply(`✅ Created \`${sub}.${domain}\` for <@${user.id}>.`);
    }
    return interaction.editReply(`❌ Failed: ${JSON.stringify(res.errors)}`);
  }

  if (commandName === 'give-subdomain') {
    const user = interaction.options.getUser('user');
    const full = interaction.options.getString('subdomain');
    const found = subs.find(s => s.full === full);
    if (!found) return interaction.editReply('❌ Subdomain not tracked.');
    found.ownerId = user.id;
    saveJSON(SUB_FILE, subs);
    return interaction.editReply(`✅ \`${full}\` assigned to <@${user.id}>.`);
  }

  if (commandName === 'all-subdomains') {
    const embed = new EmbedBuilder()
      .setTitle('All Tracked Subdomains')
      .setColor(0xffaa00)
      .setDescription(subs.length
        ? subs.map(s => `\`${s.full}\` — <@${s.ownerId}> — ${s.active ? '🟢' : '🔴'}`).join('\n').slice(0, 4000)
        : 'No subdomains tracked.');
    return interaction.editReply({ embeds: [embed] });
  }

  if (commandName === 'logs-subdomains') {
    const logs = loadJSON(LOG_FILE, []).slice(-15).reverse();
    return interaction.editReply(
      `📜 Recent logs:\n${logs.map(l => `[${l.time}] ${l.msg}`).join('\n') || 'None'}`
    );
  }

  if (commandName === 'status-subdomain') {
    const full = interaction.options.getString('subdomain');
    const found = subs.find(s => s.full === full);
    if (!found) return interaction.editReply('❌ Not tracked.');
    return interaction.editReply(
      `🔍 \`${full}\` — ${found.active ? 'Active' : 'Inactive'}\nExpires: ${found.expiresAt || 'Never'}`
    );
  }

  if (commandName === 'set-expirey-time-to-subdomain') {
    const full = interaction.options.getString('subdomain');
    const days = interaction.options.getInteger('days');
    const found = subs.find(s => s.full === full);
    if (!found) return interaction.editReply('❌ Not tracked.');
    found.expiresAt = new Date(Date.now() + days * 86400000).toISOString();
    saveJSON(SUB_FILE, subs);
    return interaction.editReply(`✅ Expiry set to ${found.expiresAt}`);
  }

  if (commandName === 'remove-expirey-time-to-subdomain') {
    const full = interaction.options.getString('subdomain');
    const found = subs.find(s => s.full === full);
    if (!found) return interaction.editReply('❌ Not tracked.');
    found.expiresAt = null;
    saveJSON(SUB_FILE, subs);
    return interaction.editReply(`✅ Expiry removed for \`${full}\`.`);
  }

  if (commandName === 'active-all-subdomains' || commandName === 'unactive-all-subdomains') {
    const active = commandName === 'active-all-subdomains';
    subs.forEach(s => s.active = active);
    saveJSON(SUB_FILE, subs);
    return interaction.editReply(`✅ All subdomains set to ${active ? 'Active' : 'Inactive'}.`);
  }

  if (commandName === 'add-main-domain') {
    const domain = interaction.options.getString('domain');
    const zones = await getZones();
    if (zones.find(z => z.name === domain)) {
      return interaction.editReply(`✅ \`${domain}\` already exists in Cloudflare.`);
    }
    const res = await cfRequest('POST', '/zones', { name: domain, type: 'full' });
    return interaction.editReply(
      res.success
        ? `✅ Main domain \`${domain}\` added.`
        : `❌ Failed: ${JSON.stringify(res.errors)}`
    );
  }

  if (commandName === 'remove-main-domain') {
    const domain = interaction.options.getString('domain');
    const zoneId = await getZoneId(domain);
    if (!zoneId) return interaction.editReply('❌ Domain not found in Cloudflare.');
    const res = await cfRequest('DELETE', `/zones/${zoneId}`);
    return interaction.editReply(
      res.success
        ? `✅ \`${domain}\` removed from Cloudflare.`
        : `❌ Failed: ${JSON.stringify(res.errors)}`
    );
  }

  if (commandName === 'domains-info') {
    const zones = await getZones();
    const embed = new EmbedBuilder()
      .setTitle('Cloudflare Domains')
      .setColor(0x3366ff)
      .setDescription(zones.map(z => `**${z.name}** — ${z.status}`).join('\n') || 'None');
    return interaction.editReply({ embeds: [embed] });
  }

  if (commandName === 'delete-all-subdomains') {
    let count = 0;
    for (const s of subs) {
      const parts = s.full.split('.');
      const sub = parts.shift();
      const domain = parts.join('.');
      if (s.recordId) {
        const del = await deleteDnsRecord(domain, s.recordId);
        if (del.success) count++;
      }
    }
    saveJSON(SUB_FILE, []);
    return interaction.editReply(`✅ Deleted ${count} subdomains.`);
  }

  if (commandName === 'delete-subsdomain') {
    const full = interaction.options.getString('subdomain');
    const idx = subs.findIndex(s => s.full === full);
    if (idx === -1) return interaction.editReply('❌ Not tracked.');
    const parts = full.split('.');
    const sub = parts.shift();
    const domain = parts.join('.');
    if (subs[idx].recordId) await deleteDnsRecord(domain, subs[idx].recordId);
    subs.splice(idx, 1);
    saveJSON(SUB_FILE, subs);
    return interaction.editReply(`✅ \`${full}\` deleted.`);
  }

  if (commandName === 'help-admin') {
    const embed = new EmbedBuilder()
      .setTitle('Aloooz Hosting — Admin Commands')
      .setColor(0xff3333)
      .setDescription(
        '`/create-subdomain` `/give-subdomain` `/all-subdomains` `/logs-subdomains` ' +
        '`/status-subdomain` `/set-expirey-time-to-subdomain` `/remove-expirey-time-to-subdomain` ' +
        '`/active-all-subdomains` `/unactive-all-subdomains` `/add-main-domain` ' +
        '`/remove-main-domain` `/domains-info` `/delete-all-subdomains` `/delete-subsdomain` `/help-admin`'
      );
    return interaction.editReply({ embeds: [embed] });
  }
});

// ========== Expiry Auto-Check ==========
setInterval(async () => {
  const subs = loadJSON(SUB_FILE, []);
  let changed = false;
  for (const s of subs) {
    if (s.expiresAt && new Date(s.expiresAt) < new Date() && s.active) {
      s.active = false;
      changed = true;
      if (s.recordId) {
        const parts = s.full.split('.');
        const sub = parts.shift();
        const domain = parts.join('.');
        await deleteDnsRecord(domain, s.recordId);
      }
    }
  }
  if (changed) saveJSON(SUB_FILE, subs);
}, 60000);

// ========== Ready ==========
client.once('ready', async () => {
  console.log(`✅ Logged in as ${client.user.tag}`);
  const rest = new REST({ version: '10' }).setToken(process.env.DISCORD_TOKEN);
  await rest.put(Routes.applicationCommands(client.user.id), { body: commands });
  console.log('✅ Slash commands registered');
});

client.login(process.env.DISCORD_TOKEN);