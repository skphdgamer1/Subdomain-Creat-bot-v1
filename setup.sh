#!/bin/bash
# ============================================================
#  ALOOZ HOSTING - One Click Installer & Management Panel
#  Compatible: Any Linux VPS (Non-KVM / Non-LXC / Non-Docker / Non-QEMU)
# ============================================================

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$SCRIPT_DIR/.env"
DATA_DIR="$SCRIPT_DIR/data"
DOMAIN_FILE="$DATA_DIR/main_domains.txt"

# ---------- Animated Banner ----------
show_banner() {
    clear
    local frames=(
        "  ╔══════════════════════════════════════════════╗\n  ║                                              ║\n  ║          A L O O Z   H O S T I N G           ║\n  ║                                              ║\n  ╚══════════════════════════════════════════════╝"
        "  ╔══════════════════════════════════════════════╗\n  ║  █████╗ ██╗      ██████╗  ██████╗ ███████╗   ║\n  ║ ██╔══██╗██║     ██╔═══██╗██╔═══██╗╚══███╔╝   ║\n  ║ ███████║██║     ██║   ██║██║   ██║  ███╔╝    ║\n  ║ ██╔══██║██║     ██║   ██║██║   ██║ ███╔╝     ║\n  ║ ██║  ██║███████╗╚██████╔╝╚██████╔╝███████╗   ║\n  ║ ╚═╝  ╚═╝╚══════╝ ╚═════╝  ╚═════╝ ╚══════╝   ║\n  ║               H O S T I N G                  ║\n  ╚══════════════════════════════════════════════╝"
    )
    for f in "${frames[@]}"; do
        clear
        echo -e "${CYAN}$f${NC}"
        sleep 0.25
    done
    echo -e "${GREEN}  [✓] Aloooz Hosting System Ready${NC}\n"
}

# ---------- Dependencies ----------
install_deps() {
    echo -e "${CYAN}[*] Installing Node.js, PM2, jq, curl...${NC}"
    if ! command -v node &>/dev/null; then
        curl -fsSL https://deb.nodesource.com/setup_20.x | sudo -E bash - > /dev/null 2>&1
        sudo apt-get install -y nodejs > /dev/null 2>&1
    fi
    if ! command -v pm2 &>/dev/null; then
        sudo npm install -g pm2 > /dev/null 2>&1
    fi
    sudo apt-get install -y jq curl > /dev/null 2>&1 || true
    echo -e "${GREEN}[✓] Dependencies ready${NC}"
}

# ---------- Install Node packages ----------
install_packages() {
    cd "$SCRIPT_DIR"
    [ -f package.json ] || npm init -y > /dev/null 2>&1
    npm install discord.js axios dotenv > /dev/null 2>&1
    echo -e "${GREEN}[✓] Node packages installed${NC}"
}

# ---------- Credentials Setup ----------
setup_env() {
    echo ""
    read -p "  Enter Discord Bot Token     : " BOT_TOKEN
    read -p "  Enter Owner Discord ID      : " OWNER_ID
    read -p "  Enter Cloudflare API Token  : " CF_TOKEN

    cat > "$ENV_FILE" << EOF
DISCORD_TOKEN=$BOT_TOKEN
OWNER_ID=$OWNER_ID
CF_API_TOKEN=$CF_TOKEN
EOF
    chmod 600 "$ENV_FILE"
    echo -e "${GREEN}[✓] Credentials saved to .env${NC}"
}

# ---------- Start / Restart ----------
start_bot() {
    cd "$SCRIPT_DIR"
    pm2 delete aloooz-bot > /dev/null 2>&1 || true
    pm2 start bot.js --name aloooz-bot > /dev/null 2>&1
    pm2 save > /dev/null 2>&1
    echo -e "${GREEN}[✓] Bot started with PM2${NC}"
}

restart_bot() {
    pm2 restart aloooz-bot > /dev/null 2>&1
    echo -e "${GREEN}[✓] Bot restarted${NC}"
}

# ---------- Domain Management ----------
add_main_domain() {
    mkdir -p "$DATA_DIR"
    read -p "  Enter main domain (e.g. aloooz.bond): " DOMAIN
    echo "$DOMAIN" >> "$DOMAIN_FILE"
    sort -u "$DOMAIN_FILE" -o "$DOMAIN_FILE"
    echo -e "${GREEN}[✓] Added: $DOMAIN${NC}"
}

remove_main_domain() {
    if [ ! -f "$DOMAIN_FILE" ]; then
        echo -e "${RED}[!] No domain list found${NC}"
        return
    fi
    read -p "  Enter main domain to remove: " DOMAIN
    grep -v "^${DOMAIN}$" "$DOMAIN_FILE" > "$DATA_DIR/tmp.txt" || true
    mv "$DATA_DIR/tmp.txt" "$DOMAIN_FILE"
    echo -e "${GREEN}[✓] Removed: $DOMAIN${NC}"
}

# ---------- VPS Resources ----------
show_resources() {
    echo ""
    echo -e "${CYAN}=== VPS Resources ===${NC}"
    echo "CPU Usage : $(top -bn1 | grep 'Cpu(s)' | awk '{print $2+$4"%"}')"
    echo "Memory    : $(free -m | awk 'NR==2{printf "%.2f%% (%sMB / %sMB)", $3*100/$2, $3, $2}')"
    echo "Disk      : $(df -h / | awk 'NR==2{print $5 " used of " $2}')"
    echo "Uptime    : $(uptime -p)"
    echo "Bot Status: $(pm2 jlist 2>/dev/null | jq -r '.[] | select(.name=="aloooz-bot") | .pm2_env.status' 2>/dev/null || echo 'unknown')"
}

# ---------- Update / Uninstall / Reinstall ----------
update_system() {
    echo -e "${CYAN}[*] Updating system...${NC}"
    cd "$SCRIPT_DIR"
    git pull > /dev/null 2>&1 || echo -e "${YELLOW}[!] Git pull skipped${NC}"
    install_packages
    restart_bot
    echo -e "${GREEN}[✓] System updated${NC}"
}

uninstall_system() {
    read -p "  Are you sure? (y/n): " confirm
    [ "$confirm" != "y" ] && return
    pm2 delete aloooz-bot > /dev/null 2>&1 || true
    pm2 save > /dev/null 2>&1
    rm -rf "$SCRIPT_DIR/node_modules" "$SCRIPT_DIR/package.json" \
           "$SCRIPT_DIR/package-lock.json" "$ENV_FILE" "$DATA_DIR"
    echo -e "${GREEN}[✓] System uninstalled (bot.js & setup.sh kept)${NC}"
}

reinstall_system() {
    uninstall_system
    install_deps
    setup_env
    install_packages
    start_bot
    echo -e "${GREEN}[✓] System reinstalled${NC}"
}

# ---------- Management Panel ----------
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
            1)  setup_env; restart_bot ;;
            2)  add_main_domain ;;
            3)  remove_main_domain ;;
            4)  add_main_domain ;;
            5)  remove_main_domain ;;
            6)  pm2 status aloooz-bot ;;
            7)  restart_bot ;;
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

# ========== MAIN ==========
if [ ! -f "$ENV_FILE" ]; then
    show_banner
    install_deps
    setup_env
    install_packages
    start_bot
fi

management_panel