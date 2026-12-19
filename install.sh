#!/bin/bash
# =====================================================
#  ALOOZ HOSTING — Full Fixed One-Click Installer
#  Features: 12-Option Panel + Discord Bot + Cloudflare
# =====================================================

set -e
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; MAGENTA='\033[0;35m'; NC='\033[0m'

APP_DIR="/opt/aloooz-bot"
CONF_FILE="/etc/aloooz-bot.conf"
LOG_FILE="/var/log/aloooz-bot-install.log"
BOT_REPO_RAW="https://raw.githubusercontent.com/skphdgamer1/Subdomain-Creat-bot-v1/main"

if [[ $EUID -ne 0 ]]; then
   echo -e "${RED}ERROR: Run as root (sudo bash install.sh)${NC}"; exit 1
fi

animate_banner() {
    clear
    local text="ALOOZ HOSTING"
    local colors=("$RED" "$YELLOW" "$GREEN" "$CYAN" "$MAGENTA")
    echo ""; echo ""
    for i in {0..2}; do
        for ((j=0; j<${#text}; j++)); do
            local c=${colors[$((RANDOM % 5))]}
            echo -ne "${c}${text:$j:1}${NC}"; sleep 0.04
        done
        echo ""; sleep 0.2
    done
    echo -e "${CYAN}===============================================${NC}"
    echo -e "${GREEN}       Welcome to ALOOZ HOSTING BOT${NC}"
    echo -e "${CYAN}===============================================${NC}"
    echo ""; sleep 1
}

collect_inputs() {
    clear
    echo -e "${CYAN}====================================================${NC}"
    echo -e "${YELLOW}     PLEASE ENTER YOUR BOT SETUP INFORMATION        ${NC}"
    echo -e "${CYAN}====================================================${NC}"
    echo ""

    echo -e "${GREEN}➤ 1. Enter Discord Bot Token:${NC}"
    while true; do
        read -p "   " BOT_TOKEN
        BOT_TOKEN=$(echo "$BOT_TOKEN" | tr -d '[:space:]')
        [[ -n "$BOT_TOKEN" ]] && break || echo -e "${RED}   [!] Token cannot be empty.${NC}"
    done
    echo ""

    echo -e "${GREEN}➤ 2. Enter Owner Discord ID:${NC}"
    while true; do
        read -p "   " OWNER_ID
        OWNER_ID=$(echo "$OWNER_ID" | tr -d '[:space:]')
        [[ -n "$OWNER_ID" ]] && break || echo -e "${RED}   [!] Owner ID cannot be empty.${NC}"
    done
    echo ""

    echo -e "${GREEN}➤ 3. Enter Cloudflare API Token:${NC}"
    while true; do
        read -p "   " CF_TOKEN
        CF_TOKEN=$(echo "$CF_TOKEN" | tr -d '[:space:]')
        [[ -n "$CF_TOKEN" ]] && break || echo -e "${RED}   [!] CF Token cannot be empty.${NC}"
    done
    echo ""

    echo -e "${GREEN}➤ 4. Enter Main Domain (e.g., aloooz.bond):${NC}"
    while true; do
        read -p "   " MAIN_DOMAIN
        MAIN_DOMAIN=$(echo "$MAIN_DOMAIN" | tr -d '[:space:]')
        [[ -n "$MAIN_DOMAIN" ]] && break || echo -e "${RED}   [!] Domain cannot be empty.${NC}"
    done
    echo ""

    echo -e "${GREEN}✅ Inputs received! Starting installation in 3 seconds...${NC}"
    sleep 3
}

install_deps() {
    echo -e "${YELLOW}[*] Installing system packages...${NC}"
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -y >>"$LOG_FILE" 2>&1 || true
    apt-get install -y curl wget git jq ca-certificates >>"$LOG_FILE" 2>&1 || true

    if ! command -v node &>/dev/null; then
        curl -fsSL https://deb.nodesource.com/setup_20.x | bash - >>"$LOG_FILE" 2>&1 || true
        apt-get install -y nodejs >>"$LOG_FILE" 2>&1 || true
    fi
    npm install -g pm2 >>"$LOG_FILE" 2>&1 || true
    echo -e "${GREEN}[+] Dependencies installed${NC}"
}

deploy_bot() {
    echo -e "${YELLOW}[*] Deploying Aloooz Bot...${NC}"
    mkdir -p "$APP_DIR/data"

    # Try downloading bot.js from GitHub; if 404, use built-in fallback
    if curl -fsSL "$BOT_REPO_RAW/bot.js" -o "$APP_DIR/bot.js" 2>/dev/null && [ -s "$APP_DIR/bot.js" ]; then
        echo -e "${GREEN}[+] Downloaded bot.js from GitHub${NC}"
    else
        echo -e "${YELLOW}[!] bot.js not found in GitHub repo. Generating built-in bot.js...${NC}"
        cat > "$APP_DIR/bot.js" << 'BOTEOF'
require('dotenv').config();
const { Client, GatewayIntentBits, SlashCommandBuilder, REST, Routes, EmbedBuilder } = require('discord.js');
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

const loadJSON = (f, def) => fs.existsSync(f) ? JSON.parse(fs.readFileSync(f, 'utf8')) : def;
const saveJSON = (f, d) => fs.writeFileSync(f, JSON.stringify(d, null, 2));
const logAction = (msg) => {
  const logs = loadJSON(LOG_FILE, []);
  logs.push({ time: new Date().toISOString(), msg });
  saveJSON(LOG_FILE, logs.slice(-500));
};

async function cfRequest(method, endpoint, data = null) {
  try {
    const res = await axios({
      method, url: `${CF_API}${endpoint}`,
      headers: { Authorization: `Bearer ${CF_TOKEN}`, 'Content-Type': 'application/json' },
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
    content, ttl: 1, proxied: isProxiable ? proxied : false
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

const commands = [
  new SlashCommandBuilder().setName('my-subdomain').setDescription('View your subdomains'),
  new SlashCommandBuilder().setName('subdomain-connect-to-cloudflare')
    .setDescription('Connect a subdomain to Cloudflare')
    .addStringOption(o => o.setName('domain').setDescription('Main domain').setRequired(true))
    .addStringOption(o => o.setName('subdomain').setDescription('Subdomain prefix').setRequired(true))
    .addStringOption(o => o.setName('content').setDescription('IP or CNAME target').setRequired(true)),
  new SlashCommandBuilder().setName('subdomain-status')
    .setDescription('Check subdomain status')
    .addStringOption(o => o.setName('subdomain').setDescription('Full subdomain').setRequired(true)),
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

  if (commandName === 'my-subdomain') {
    const mine = subs.filter(s => s.ownerId === interaction.user.id);
    const embed = new EmbedBuilder().setTitle('Your Subdomains').setColor(0x00ff99)
      .setDescription(mine.length ? mine.map(s => `\`${s.full}\` — ${s.active ? '🟢 Active' : '🔴 Inactive'}`).join('\n') : 'You have no subdomains.');
    return interaction.editReply({ embeds: [embed] });
  }

  if (commandName === 'subdomain-connect-to-cloudflare') {
    const domain = interaction.options.getString('domain');
    const sub = interaction.options.getString('subdomain');
    const content = interaction.options.getString('content');
    const res = await createDnsRecord(domain, sub, 'CNAME', content);
    if (res.success) {
      subs.push({ full: `${sub}.${domain}`, ownerId: interaction.user.id, active: true, expiresAt: null, recordId: res.result.id });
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
    const parts = full.split('.'); const sub = parts.shift(); const domain = parts.join('.');
    const rec = await listDnsRecords(domain, sub);
    return interaction.editReply(`🔍 \`${full}\` — ${found.active ? 'Active' : 'Inactive'}\nExpires: ${found.expiresAt || 'Never'}\nDNS Records: ${rec.success ? rec.result.length : 'error'}`);
  }

  if (commandName === 'add-nameservers') {
    const domain = interaction.options.getString('domain');
    const sub = interaction.options.getString('subdomain');
    const ns1 = interaction.options.getString('ns1');
    const ns2 = interaction.options.getString('ns2');
    const r1 = await createDnsRecord(domain, sub, 'NS', ns1, false);
    const r2 = await createDnsRecord(domain, sub, 'NS', ns2, false);
    if (r1.success && r2.success) return interaction.editReply(`✅ Nameservers added for \`${sub}.${domain}\`.`);
    return interaction.editReply(`❌ Failed: ${JSON.stringify(r1.errors || r2.errors)}`);
  }

  if (commandName === 'add-dns') {
    const domain = interaction.options.getString('domain');
    const sub = interaction.options.getString('subdomain');
    const type = interaction.options.getString('type').toUpperCase();
    const content = interaction.options.getString('content');
    const res = await createDnsRecord(domain, sub, type, content);
    return interaction.editReply(res.success ? `✅ DNS added: \`${sub}.${domain}\` → ${type} \`${content}\`` : `❌ Failed: ${JSON.stringify(res.errors)}`);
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
    const embed = new EmbedBuilder().setTitle('Aloooz Hosting — User Commands').setColor(0x00ffff)
      .setDescription('`/my-subdomain` — View your subdomains\n`/subdomain-connect-to-cloudflare` — Connect a subdomain\n`/subdomain-status` — Check status\n`/add-nameservers` — Add NS records\n`/add-dns` — Add DNS record\n`/remove-nameservers` — Remove NS\n`/remove-dns` — Remove DNS\n`/help` — This help');
    return interaction.editReply({ embeds: [embed] });
  }

  if (commandName === 'create-subdomain') {
    const user = interaction.options.getUser('user');
    const domain = interaction.options.getString('domain');
    const sub = interaction.options.getString('subdomain');
    const type = interaction.options.getString('type').toUpperCase();
    const content = interaction.options.getString('content');
    const res = await createDnsRecord(domain, sub, type, content);
    if (res.success) {
      subs.push({ full: `${sub}.${domain}`, ownerId: user.id, active: true, expiresAt: null, recordId: res.result.id });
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
    found.ownerId = user.id; saveJSON(SUB_FILE, subs);
    return interaction.editReply(`✅ \`${full}\` assigned to <@${user.id}>.`);
  }

  if (commandName === 'all-subdomains') {
    const embed = new EmbedBuilder().setTitle('All Tracked Subdomains').setColor(0xffaa00)
      .setDescription(subs.length ? subs.map(s => `\`${s.full}\` — <@${s.ownerId}> — ${s.active ? '🟢' : '🔴'}`).join('\n').slice(0, 4000) : 'No subdomains tracked.');
    return interaction.editReply({ embeds: [embed] });
  }

  if (commandName === 'logs-subdomains') {
    const logs = loadJSON(LOG_FILE, []).slice(-15).reverse();
    return interaction.editReply(`📜 Recent logs:\n${logs.map(l => `[${l.time}] ${l.msg}`).join('\n') || 'None'}`);
  }

  if (commandName === 'status-subdomain') {
    const full = interaction.options.getString('subdomain');
    const found = subs.find(s => s.full === full);
    if (!found) return interaction.editReply('❌ Not tracked.');
    return interaction.editReply(`🔍 \`${full}\` — ${found.active ? 'Active' : 'Inactive'}\nExpires: ${found.expiresAt || 'Never'}`);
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
    found.expiresAt = null; saveJSON(SUB_FILE, subs);
    return interaction.editReply(`✅ Expiry removed for \`${full}\`.`);
  }

  if (commandName === 'active-all-subdomains' || commandName === 'unactive-all-subdomains') {
    const active = commandName === 'active-all-subdomains';
    subs.forEach(s => s.active = active); saveJSON(SUB_FILE, subs);
    return interaction.editReply(`✅ All subdomains set to ${active ? 'Active' : 'Inactive'}.`);
  }

  if (commandName === 'add-main-domain') {
    const domain = interaction.options.getString('domain');
    const zones = await getZones();
    if (zones.find(z => z.name === domain)) return interaction.editReply(`✅ \`${domain}\` already exists in Cloudflare.`);
    const res = await cfRequest('POST', '/zones', { name: domain, type: 'full' });
    return interaction.editReply(res.success ? `✅ Main domain \`${domain}\` added.` : `❌ Failed: ${JSON.stringify(res.errors)}`);
  }

  if (commandName === 'remove-main-domain') {
    const domain = interaction.options.getString('domain');
    const zoneId = await getZoneId(domain);
    if (!zoneId) return interaction.editReply('❌ Domain not found in Cloudflare.');
    const res = await cfRequest('DELETE', `/zones/${zoneId}`);
    return interaction.editReply(res.success ? `✅ \`${domain}\` removed from Cloudflare.` : `❌ Failed: ${JSON.stringify(res.errors)}`);
  }

  if (commandName === 'domains-info') {
    const zones = await getZones();
    const embed = new EmbedBuilder().setTitle('Cloudflare Domains').setColor(0x3366ff)
      .setDescription(zones.map(z => `**${z.name}** — ${z.status}`).join('\n') || 'None');
    return interaction.editReply({ embeds: [embed] });
  }

  if (commandName === 'delete-all-subdomains') {
    let count = 0;
    for (const s of subs) {
      const parts = s.full.split('.'); const sub = parts.shift(); const domain = parts.join('.');
      if (s.recordId) { const del = await deleteDnsRecord(domain, s.recordId); if (del.success) count++; }
    }
    saveJSON(SUB_FILE, []);
    return interaction.editReply(`✅ Deleted ${count} subdomains.`);
  }

  if (commandName === 'delete-subsdomain') {
    const full = interaction.options.getString('subdomain');
    const idx = subs.findIndex(s => s.full === full);
    if (idx === -1) return interaction.editReply('❌ Not tracked.');
    const parts = full.split('.'); const sub = parts.shift(); const domain = parts.join('.');
    if (subs[idx].recordId) await deleteDnsRecord(domain, subs[idx].recordId);
    subs.splice(idx, 1); saveJSON(SUB_FILE, subs);
    return interaction.editReply(`✅ \`${full}\` deleted.`);
  }

  if (commandName === 'help-admin') {
    const embed = new EmbedBuilder().setTitle('Aloooz Hosting — Admin Commands').setColor(0xff3333)
      .setDescription('`/create-subdomain` `/give-subdomain` `/all-subdomains` `/logs-subdomains` `/status-subdomain` `/set-expirey-time-to-subdomain` `/remove-expirey-time-to-subdomain` `/active-all-subdomains` `/unactive-all-subdomains` `/add-main-domain` `/remove-main-domain` `/domains-info` `/delete-all-subdomains` `/delete-subsdomain` `/help-admin`');
    return interaction.editReply({ embeds: [embed] });
  }
});

setInterval(async () => {
  const subs = loadJSON(SUB_FILE, []);
  let changed = false;
  for (const s of subs) {
    if (s.expiresAt && new Date(s.expiresAt) < new Date() && s.active) {
      s.active = false; changed = true;
      if (s.recordId) {
        const parts = s.full.split('.'); const sub = parts.shift(); const domain = parts.join('.');
        await deleteDnsRecord(domain, s.recordId);
      }
    }
  }
  if (changed) saveJSON(SUB_FILE, subs);
}, 60000);

client.once('ready', async () => {
  console.log(`✅ Logged in as ${client.user.tag}`);
  const rest = new REST({ version: '10' }).setToken(process.env.DISCORD_TOKEN);
  await rest.put(Routes.applicationCommands(client.user.id), { body: commands });
  console.log('✅ Slash commands registered');
});

client.login(process.env.DISCORD_TOKEN);
BOTEOF
        echo -e "${GREEN}[+] Built-in bot.js generated${NC}"
    fi

    cat > "$APP_DIR/package.json" <<'EOF'
{
  "name": "aloooz-bot",
  "version": "1.0.0",
  "main": "bot.js",
  "dependencies": {
    "discord.js": "^14.15.3",
    "axios": "^1.7.2",
    "dotenv": "^16.4.5"
  }
}
EOF

    cat > "$APP_DIR/.env" <<EOF
DISCORD_TOKEN=$BOT_TOKEN
OWNER_ID=$OWNER_ID
CF_API_TOKEN=$CF_TOKEN
EOF
    chmod 600 "$APP_DIR/.env"
    echo "$MAIN_DOMAIN" > "$APP_DIR/data/main_domains.txt"

    cat > "$CONF_FILE" <<EOF
{
  "botToken": "$BOT_TOKEN",
  "ownerId": "$OWNER_ID",
  "cfToken": "$CF_TOKEN",
  "mainDomain": "$MAIN_DOMAIN"
}
EOF
    chmod 600 "$CONF_FILE"

    cd "$APP_DIR" && npm install >>"$LOG_FILE" 2>&1
    echo -e "${GREEN}[+] Bot deployed${NC}"
}

start_bot() {
    echo -e "${YELLOW}[*] Starting Bot with PM2...${NC}"
    cd "$APP_DIR"
    pm2 delete aloooz-bot >/dev/null 2>&1 || true
    pm2 start bot.js --name aloooz-bot >>"$LOG_FILE" 2>&1
    pm2 save >>"$LOG_FILE" 2>&1
    echo -e "${GREEN}[+] Bot started${NC}"
}

show_banner() {
    clear
    echo -e "${CYAN}"
    echo "  ╔══════════════════════════════════════════════╗"
    echo "  ║          A L O O Z   H O S T I N G           ║"
    echo "  ╚══════════════════════════════════════════════╝"
    echo -e "${NC}"
}

add_main_domain() {
    read -p "  Enter main domain: " DOMAIN
    echo "$DOMAIN" >> "$APP_DIR/data/main_domains.txt"
    sort -u "$APP_DIR/data/main_domains.txt" -o "$APP_DIR/data/main_domains.txt"
    echo -e "${GREEN}[✓] Added: $DOMAIN${NC}"
}

remove_main_domain() {
    read -p "  Enter main domain to remove: " DOMAIN
    grep -v "^${DOMAIN}$" "$APP_DIR/data/main_domains.txt" > "$APP_DIR/data/tmp.txt" || true
    mv "$APP_DIR/data/tmp.txt" "$APP_DIR/data/main_domains.txt"
    echo -e "${GREEN}[✓] Removed: $DOMAIN${NC}"
}

show_resources() {
    echo -e "${CYAN}=== VPS Resources ===${NC}"
    echo "CPU Usage : $(top -bn1 | grep 'Cpu(s)' | awk '{print $2+$4"%"}')"
    echo "Memory    : $(free -m | awk 'NR==2{printf "%.2f%% (%sMB / %sMB)", $3*100/$2, $3, $2}')"
    echo "Disk      : $(df -h / | awk 'NR==2{print $5 " used of " $2}')"
    echo "Uptime    : $(uptime -p 2>/dev/null || uptime)"
    echo "Bot Status: $(pm2 jlist 2>/dev/null | jq -r '.[] | select(.name=="aloooz-bot") | .pm2_env.status' 2>/dev/null || echo 'unknown')"
}

update_system() {
    echo -e "${CYAN}[*] Updating system...${NC}"
    cd "$APP_DIR"
    if curl -fsSL "$BOT_REPO_RAW/bot.js" -o bot.js.tmp 2>/dev/null && [ -s bot.js.tmp ]; then
        mv bot.js.tmp bot.js
        echo -e "${GREEN}[+] bot.js updated from GitHub${NC}"
    else
        rm -f bot.js.tmp
        echo -e "${YELLOW}[!] Could not fetch update, keeping current bot.js${NC}"
    fi
    npm install >>"$LOG_FILE" 2>&1
    pm2 restart aloooz-bot
    echo -e "${GREEN}[✓] System updated${NC}"
}

uninstall_system() {
    read -p "  Are you sure? (y/n): " confirm
    [ "$confirm" != "y" ] && return
    pm2 delete aloooz-bot >/dev/null 2>&1 || true
    pm2 save >/dev/null 2>&1
    rm -rf "$APP_DIR" "$CONF_FILE"
    echo -e "${GREEN}[✓] Uninstalled${NC}"
}

reinstall_system() {
    pm2 delete aloooz-bot >/dev/null 2>&1 || true
    collect_inputs
    deploy_bot
    start_bot
    echo -e "${GREEN}[✓] Reinstalled${NC}"
}

management_panel() {
    while true; do
        show_banner
        echo "  1.  Reset Owner ID & Bot Token"
        echo "  2.  Add main domains"
        echo "  3.  Remove main domains"
        echo "  4.  Add main domain"
        echo "  5.  Remove main domain"
        echo "  6.  Bot status"
        echo "  7.  Restart Bot"
        echo "  8.  Update full system"
        echo "  9.  Uninstall full system"
        echo "  10. Reinstall full system"
        echo "  11. VPS resources"
        echo "  12. Exit"
        echo ""
        read -p "  Select option: " opt

        case $opt in
            1)  collect_inputs; cd "$APP_DIR"; cat > .env <<EOF
DISCORD_TOKEN=$BOT_TOKEN
OWNER_ID=$OWNER_ID
CF_API_TOKEN=$CF_TOKEN
EOF
                pm2 restart aloooz-bot ;;
            2|4) add_main_domain ;;
            3|5) remove_main_domain ;;
            6)  pm2 status aloooz-bot ;;
            7)  pm2 restart aloooz-bot ;;
            8)  update_system ;;
            9)  uninstall_system ;;
            10) reinstall_system ;;
            11) show_resources ;;
            12) exit 0 ;;
            *)  echo -e "${RED}[!] Invalid option${NC}" ;;
        esac
        echo ""
        read -p "  Press Enter to continue..."
    done
}

main() {
    : > "$LOG_FILE"
    animate_banner
    collect_inputs
    install_deps
    deploy_bot
    start_bot

    clear
    echo -e "${GREEN}+--------------------------------------------------+${NC}"
    echo -e "${GREEN}|       ALOOZ HOSTING BOT INSTALLED SUCCESSFULLY    |${NC}"
    echo -e "${GREEN}+--------------------------------------------------+${NC}"
    echo -e " 🤖 Bot Dir  : ${CYAN}$APP_DIR${NC}"
    echo -e " 📄 Config   : ${CYAN}$CONF_FILE${NC}"
    echo -e "${GREEN}+--------------------------------------------------+${NC}"
    echo ""
    sleep 2
    management_panel
}

main