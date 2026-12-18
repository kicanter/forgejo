#!/bin/bash
# Installs the Forgejo stack on a homesrv host: the git-over-SSH passthrough on
# the host (Forgejo's "SSHing shim"), and the compose project in
# /opt/stacks/forgejo. Requires homesrv's setup (edge network, caddy-site,
# ssh-users group) to have run first. Safe to re-run.
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

if [ "$EUID" -ne 0 ]; then
    echo -e "${RED}Please run with sudo${NC}"
    exit 1
fi

if ! command -v caddy-site &>/dev/null || ! docker network inspect edge &>/dev/null; then
    echo -e "${RED}homesrv platform not found (caddy-site / edge network). Run homesrv's setup.sh first.${NC}"
    exit 1
fi

STACK_DIR="/opt/stacks/forgejo"
REAL_USER=${SUDO_USER:-$USER}

echo -e "${BLUE}Setting up the git user...${NC}"
if ! id "git" &>/dev/null; then
    adduser --disabled-password --gecos "" git
fi
groupadd -f ssh-users
usermod -aG ssh-users git
# sshd runs Forgejo's command= entries through the login shell.
usermod -s /bin/bash git
# adduser --disabled-password leaves "!" (locked), and with UsePAM no sshd
# refuses locked accounts even for key logins. "*" means no password, unlocked.
usermod -p '*' git
GIT_UID=$(id -u git)
GIT_GID=$(id -g git)
GIT_SSH=/home/git/.ssh
install -d -m 700 -o git -g git "$GIT_SSH"
touch "$GIT_SSH/authorized_keys"
chown git:git "$GIT_SSH/authorized_keys"
chmod 600 "$GIT_SSH/authorized_keys"

# Keys Forgejo wrote before $GIT_SSH was shared with the container.
OLD_KEYS="$STACK_DIR/data/git/.ssh/authorized_keys"
if [ -f "$OLD_KEYS" ] && ! grep -q '^# gitea public key' "$GIT_SSH/authorized_keys"; then
    cat "$OLD_KEYS" >> "$GIT_SSH/authorized_keys"
fi

# The shim logs into the container with this key. "restrict" disables
# forwarding and ttys; the container only needs to run the forwarded command.
if [ ! -f "$GIT_SSH/id_ed25519" ]; then
    sudo -u git ssh-keygen -q -t ed25519 -N "" -C "forgejo-shim" -f "$GIT_SSH/id_ed25519"
fi
SHIM_KEY="restrict $(cat "$GIT_SSH/id_ed25519.pub")"
grep -qxF "$SHIM_KEY" "$GIT_SSH/authorized_keys" || echo "$SHIM_KEY" >> "$GIT_SSH/authorized_keys"

echo -e "${BLUE}Installing the SSH shim...${NC}"
install -m 755 host/gitea /usr/local/bin/gitea
# Replaced by the shim: the old docker-exec shell and its ForceCommand drop-in.
rm -f /usr/local/bin/forgejo-shell /etc/ssh/sshd_config.d/forgejo.conf
sshd -t && systemctl restart ssh

echo -e "${BLUE}Installing stack to $STACK_DIR...${NC}"
mkdir -p "$STACK_DIR/data"
chown "$REAL_USER:$REAL_USER" "$STACK_DIR"
# The container runs as the git user, so it owns the data.
chown -R git:git "$STACK_DIR/data"
cp compose.yaml forgejo.caddy "$STACK_DIR/"
# UI overrides (custom/ mirrors Forgejo's custom path, /data/gitea).
cp -r custom/. "$STACK_DIR/data/gitea/"
chown -R git:git "$STACK_DIR/data/gitea/templates"
printf 'GIT_UID=%s\nGIT_GID=%s\n' "$GIT_UID" "$GIT_GID" > "$STACK_DIR/.env"
# docker compose runs as $REAL_USER, so it must own what compose reads.
chown "$REAL_USER:$REAL_USER" "$STACK_DIR/compose.yaml" "$STACK_DIR/forgejo.caddy" "$STACK_DIR/.env"

echo -e "${BLUE}Installing the GitHub mirror job...${NC}"
install -m 755 host/mirror-github /usr/local/bin/mirror-github
sed "s/REAL_USER/$REAL_USER/" host/mirror-github.service > /etc/systemd/system/mirror-github.service
install -m 644 host/mirror-github.timer /etc/systemd/system/mirror-github.timer
MIRROR_ENV="$STACK_DIR/mirror.env"
if [ ! -f "$MIRROR_ENV" ]; then
    install -m 600 -o "$REAL_USER" -g "$REAL_USER" mirror.env.example "$MIRROR_ENV"
fi
systemctl daemon-reload
if grep -q '^GITHUB_TOKEN=.' "$MIRROR_ENV" && grep -q '^FORGEJO_TOKEN=.' "$MIRROR_ENV"; then
    systemctl enable --now mirror-github.timer
    MIRROR_NEXT=""
else
    MIRROR_NEXT="  Fill in the tokens in ${BLUE}$MIRROR_ENV${NC}, then rerun setup to enable the daily mirror job."
fi

echo -e "${GREEN}Forgejo setup complete!${NC}"
echo -e "Next:"
echo -e "  ${BLUE}cd $STACK_DIR && docker compose up -d${NC}"
echo -e "  ${BLUE}ssh -o IdentitiesOnly=yes -i ~/.ssh/<key> -T git@kicanter.dev${NC}  (from your machine)"
echo -e "  ${BLUE}caddy-site install forgejo $STACK_DIR/forgejo.caddy${NC}"
echo -e "First time? Finish setup at https://git.kicanter.dev"
[ -z "$MIRROR_NEXT" ] || echo -e "$MIRROR_NEXT"
