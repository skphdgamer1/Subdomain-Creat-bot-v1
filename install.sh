#!/bin/bash
# =====================================================
#  ALOOZ HOSTING — One-Click Bot & Panel Installer
#  Works on any Linux VPS (No KVM/LXC/Docker/QEMU needed)
# =====================================================

set -e
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; MAGENTA='\033[0;35m'; NC='\033[0m'

APP_DIR="/opt/aloooz-bot"
CONF_FILE="/etc/aloooz-bot.conf"
LOG_FILE="/var/log/aloooz-bot-install.log"
BOT_REPO="https://raw.githubusercontent.com/skphdplayz/alooz-website-v1/main"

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
    echo ""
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
    read -p "   " MAIN_DOMAIN
    MAIN_DOMAIN=$(echo "$MAIN_DOMAIN" | tr -d '[:space:]')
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
    
    # Download bot.js from your repo
    curl -fsSL "$BOT_REPO/bot.js" -o "$APP_DIR/bot.js" || {
        echo -e "${RED}[!] Failed to download bot.js. Make sure bot.js is in the repo root.${NC}"
        exit 1
    }
    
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
    echo -e "${GREEN}[+] Bot files deployed${NC}"
}

start_bot() {
    echo -e "${YELLOW}[*] Starting Bot with PM2...${NC}"
    cd "$APP_DIR"
    pm2 delete aloooz-bot >/dev/null 2>&1 || true
    pm2 start bot.js --name aloooz-bot >>"$LOG_FILE" 2>&1
    pm2 save >>"$LOG_FILE" 2>&1
    echo -e "${GREEN}[+] Bot started${NC}"
}

# ---------- Management Panel ----------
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
            1)  collect_inputs; pm2 restart aloooz-bot ;;
            2|4) add_main_domain ;;
            3|5) remove_main_domain ;;
            6)  pm2 status aloooz-bot ;;
            7)  pm2 restart aloooz-bot ;;
            8)  cd "$APP_DIR" && curl -fsSL "$BOT_REPO/bot.js" -o bot.js && npm install && pm2 restart aloooz-bot ;;
            9)  pm2 delete aloooz-bot; rm -rf "$APP_DIR" "$CONF_FILE"; echo -e "${GREEN}[✓] Uninstalled${NC}" ;;
            10) pm2 delete aloooz-bot >/dev/null 2>&1 || true; deploy_bot; start_bot ;;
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