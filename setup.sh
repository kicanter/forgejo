#!/bin/bash
# Installs the Forgejo stack on a homesrv host: the git SSH passthrough on the
# host, and the compose project in /opt/stacks/forgejo. Requires homesrv's
# setup (edge network, caddy-site, sshd drop-in support) to have run first.
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

if [ "$EUID" -ne 0 ]; then
    echo -e "${RED}Please run with sudo${NC}"
    exit 1
fi

if [ ! -f ".env" ]; then
    echo -e "${RED}Error: .env file not found! Copy .env.example and fill it in.${NC}"
    exit 1
fi

if ! command -v caddy-site &>/dev/null || ! docker network inspect edge &>/dev/null; then
    echo -e "${RED}homesrv platform not found (caddy-site / edge network). Run homesrv's setup.sh first.${NC}"
    exit 1
fi

STACK_DIR="/opt/stacks/forgejo"
REAL_USER=${SUDO_USER:-$USER}

echo -e "${BLUE}Setting up Forgejo SSH passthrough...${NC}"
if ! id "git" &>/dev/null; then
    adduser --disabled-password --gecos "" git
fi
groupadd -f ssh-users
usermod -aG ssh-users git
install -m 755 host/forgejo-shell /usr/local/bin/forgejo-shell
usermod -s /usr/local/bin/forgejo-shell git
install -m 644 host/sshd-forgejo.conf /etc/ssh/sshd_config.d/forgejo.conf
sshd -t && systemctl restart ssh

echo -e "${BLUE}Installing stack to $STACK_DIR...${NC}"
mkdir -p "$STACK_DIR/data"
chown "$REAL_USER:$REAL_USER" "$STACK_DIR"
cp compose.yaml forgejo.caddy "$STACK_DIR/"
cp .env "$STACK_DIR/.env"
# docker compose runs as $REAL_USER, so it must own what compose reads.
chown "$REAL_USER:$REAL_USER" "$STACK_DIR/compose.yaml" "$STACK_DIR/forgejo.caddy" "$STACK_DIR/.env"
chmod 600 "$STACK_DIR/.env"

echo -e "${GREEN}Forgejo setup complete!${NC}"
echo -e "Next:"
echo -e "  ${BLUE}cd $STACK_DIR && docker compose up -d${NC}"
echo -e "  ${BLUE}caddy-site install forgejo $STACK_DIR/forgejo.caddy${NC}"
echo -e "First time? Finish setup at https://git.kicanter.dev"
