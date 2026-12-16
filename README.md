# entrypoint

Infrastructure for one Ubuntu VPS running Docker. Caddy serves HTTPS for `*.DOMAIN` and the apex `DOMAIN`, routing requests to containers by their labels. Each app lives in its own public GitHub repo. A cron job on the VPS runs `deploy.sh` every minute. It pulls this repo and every app repo listed in `apps.txt`, and redeploys any app whose commit or env file changed. There are no webhooks.

## Architecture

- `docker-compose.yml` runs `caddy` (caddy-docker-proxy, which reads Docker labels and gets certificates) and `landing` (a static page on the apex domain). Both are on the `proxy` network.
- `landing/` is the apex page. `deploy.sh` copies `apps.txt` to `landing/apps.txt` on every run, and the page builds one card per app from it, linking to `<name>.DOMAIN`. Nothing in the landing page needs editing when an app is added.
- Each app is a compose project in `apps/<name>`, cloned from its repo. Its `caddy` label serves `<name>.DOMAIN`.
- `deploy.sh` keeps `apps/` in sync with the repos, links each app's `.env` to `env/<name>.env`, and runs `docker compose up` when a commit or env file changes.
- `apps/`, `env/`, and `state/` exist only on the VPS and are gitignored.

## VPS bootstrap

1. Create an Ubuntu server on the latest LTS release.
2. Install Docker Engine and the compose plugin by following Docker's official Ubuntu guide: https://docs.docker.com/engine/install/ubuntu/ . Add your user to the `docker` group as described there. Also run `sudo apt install git`.
3. Open the firewall:
   ```sh
   sudo ufw allow OpenSSH
   sudo ufw allow 80
   sudo ufw allow 443
   sudo ufw enable
   ```
4. DNS: create two `A` records at your DNS provider, both pointing at the VPS IP: one for `*` and one for `@`. Caddy gets each certificate on the first request for its host over HTTP-01, so DNS must resolve and port 80 must be reachable.
5. Set `DOMAIN` and `ACME_EMAIL` in `.env` and commit and push first (see [Values to change](#values-to-change)). This keeps the VPS checkout clean for `git pull --ff-only`.
6. Clone this repo and start the infra stack:
   ```sh
   git clone <this-repo-url> /srv/infra
   cd /srv/infra && docker compose up -d
   ```
7. Add the cron job with `crontab -e` as the VPS user:
   ```
   * * * * * /srv/infra/deploy.sh >> /srv/infra/deploy.log 2>&1
   ```

## Add an app

1. Create a public GitHub repo for the app. Copy `app-template/docker-compose.yml` to its root and add a `Dockerfile`. The app must listen on the port in the `caddy.reverse_proxy` label (3000 in the template).
2. Add a line to `apps.txt`: `<name> <https-repo-url>`. The name becomes the subdomain `<name>.DOMAIN` and the compose project name.
3. Commit and push this repo. The VPS deploys the app within a minute, and the landing page lists it.

To change the landing page styling, edit `landing/index.html`, then rebuild its CSS with the standalone Tailwind CLI from `service-template` (the same command as the portfolio README):

```sh
/path/to/service-template/bin/tailwindcss -i landing/styles/input.css -o landing/css/app.css --minify
```

## Change an env var

SSH to the VPS and edit `/srv/infra/env/<name>.env`. The file's hash changes, so the app redeploys within a minute. Secrets go in this file, never in git. The file starts empty, so add the app's variables there on the VPS.

## Force a redeploy

```sh
rm /srv/infra/state/<name>
```

The next run deploys the current commit again.

## Troubleshooting

- Deploy failures: `tail -n 100 /srv/infra/deploy.log`. Each failure logs `<name>: deploy failed`, with compose output above it.
- App logs: `docker compose -p <name> logs`.
- Infra logs: `cd /srv/infra && docker compose logs caddy`.
- `deploy.sh` only pulls this repo. It does not redeploy the infra stack. After changing `docker-compose.yml` or the Caddy setup, run `cd /srv/infra && docker compose up -d` on the VPS. Edits to `landing/` show up right away because the folder is mounted.

## Values to change

Both are in `.env`:

- `DOMAIN=example.com`: your domain. It serves the apex and every app's subdomain.
- `ACME_EMAIL=you@example.com`: the email Let's Encrypt uses for the account.
