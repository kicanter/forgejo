# forgejo

[Forgejo](https://forgejo.org/) at `git.kicanter.dev`, mirroring my GitHub.
Runs as its own stack on [homesrv](https://github.com/kicanter/homesrv).

## files
* `compose.yaml`: the Forgejo container, on homesrv's `edge` network
* `forgejo.caddy`: Caddy snippet, installed with `caddy-site`
* `host/forgejo-shell`: SSH shim that forwards the host `git` user into the container
* `host/sshd-forgejo.conf`: sshd drop-in forcing the `git` user through the shim
* `setup.sh`: installs the above on the server

## git over SSH
* port 22: host sshd -> `git` user -> `forgejo-shell` -> `docker exec` into the container
* port 2222: published straight from the container

The host `git` user must be able to run `docker exec` (e.g. be in the `docker`
group) for the port 22 passthrough to work.

## setup
Requires homesrv's `setup.sh` to have run (edge network, `caddy-site`).

1. `cp .env.example .env` and fill it in
1. `sudo ./setup.sh`
1. `cd /opt/stacks/forgejo && docker compose up -d`
1. `caddy-site install forgejo /opt/stacks/forgejo/forgejo.caddy`
1. first time only: finish setup at https://git.kicanter.dev

Data lives in `/opt/stacks/forgejo/data` (repos, database, config); back it up.

## updating
Bump the image tag in `compose.yaml`, rerun `sudo ./setup.sh`, then
`docker compose up -d` in `/opt/stacks/forgejo`.
