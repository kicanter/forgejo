# forgejo

[Forgejo](https://forgejo.org/) at `git.kicanter.dev`, mirroring my GitHub.
Runs as its own stack on [homesrv](https://github.com/kicanter/homesrv).

## files
* `compose.yaml`: the Forgejo container, on homesrv's `edge` network
* `forgejo.caddy`: Caddy snippet, installed with `caddy-site`
* `host/gitea`: SSH shim installed on the host as `/usr/local/bin/gitea`
* `host/mirror-github*`: daily job that mirrors new GitHub repos (see below)
* `mirror.env.example`: template for the mirror job's tokens
* `custom/`: UI overrides, copied into Forgejo's custom path (`data/gitea`) by `setup.sh`; `templates/home.tmpl` is the homepage
* `setup.sh`: installs the above on the server

## git over SSH
Clone URLs use plain port 22 (`git@kicanter.dev:user/repo.git`). This is
Forgejo's "SSHing shim" passthrough:

1. The host's sshd authenticates the `git` user against
   `/home/git/.ssh/authorized_keys`. That directory is mounted into the
   container as `/data/git/.ssh`, so Forgejo writes every key added in the web
   UI there, each as `command="/usr/local/bin/gitea ... serv key-N"`.
1. sshd runs that command on the host: `/usr/local/bin/gitea` is the shim.
1. The shim SSHes into the container on `127.0.0.1:2222` with the host `git`
   user's own key (`/home/git/.ssh/id_ed25519`, the `restrict` line in
   `authorized_keys`) and runs the same command there, where Forgejo checks
   access and serves the repo.

The container runs as the host `git` user's UID/GID so both sides can use the
shared files. Its SSH port is published only on localhost.

Test with one key, or fail2ban may ban you for offering several:
`ssh -o IdentitiesOnly=yes -i ~/.ssh/<key> -T git@kicanter.dev`

## setup
Requires homesrv's `setup.sh` to have run (edge network, `caddy-site`).

1. `sudo ./setup.sh`
1. `cd /opt/stacks/forgejo && docker compose up -d`
1. `caddy-site install forgejo /opt/stacks/forgejo/forgejo.caddy`
1. first time only: finish setup at https://git.kicanter.dev

Data lives in `/opt/stacks/forgejo/data` (repos, database, config) and the
keys in `/home/git/.ssh`; back both up. `setup.sh` writes the stack's `.env`.

## GitHub mirrors
Every non-fork GitHub repo I own (private and archived included) is a Forgejo
pull mirror that syncs hourly. `mirror-github.timer` runs daily and creates
mirrors for repos that are new on GitHub. It never deletes anything, so a repo
removed or renamed on GitHub keeps its last copy here. Visibility matches
GitHub.

Tokens live only in `/opt/stacks/forgejo/mirror.env` (600):
* `GITHUB_TOKEN`: fine-grained, **no expiration**, All repositories,
  Contents + Metadata read-only. It can read code but not change anything.
  Forgejo also stores it inside each private mirror to keep pulling.
* `FORGEJO_TOKEN`: Forgejo token with `write:repository`

Run it now: `sudo systemctl start mirror-github`. Logs:
`journalctl -u mirror-github`. Next run: `systemctl list-timers mirror-github`.

To rotate the GitHub token, update `mirror.env`; existing mirrors keep the old
one until you change it under each repo's Settings → Mirror settings.

## updating
Bump the image tag in `compose.yaml`, rerun `sudo ./setup.sh`, then
`docker compose up -d` in `/opt/stacks/forgejo`.
