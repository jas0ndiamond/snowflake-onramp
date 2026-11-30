# Quick start

Commands to get a Snowflake running in each supported way. Details for
every mode and option are in [doc/MANUAL.md](doc/MANUAL.md).

**Only run Snowflake on a network whose owner agrees to it.** Do not run it
at work, at school, or on any other network you don't control, unless you
are authorized and know what you're doing.

Commands are for Linux, run from this folder. On other systems, replace
`bin/snowflake.sh` with:

| System | Command |
|---|---|
| macOS | `bin/snowflake.sh` (the same) |
| Windows | `powershell -ExecutionPolicy Bypass -File bin\snowflake.ps1` |

Not using a terminal? Double-click `start-linux.sh`, `start-macos.command`
or `start-windows.cmd` instead. That's the same as `bin/snowflake.sh
--firefox` ([In a separate Firefox](#in-a-separate-firefox)). Given options,
the double-click files pass them on as they are.

## In your own browser

Opens the Snowflake page in your default browser. Needs nothing installed.
Click **Enabled**, then keep the tab open. A bug in Tor's page turns it off
at every reload, including its own daily one: switch it on again then.
`--firefox` (below) turns it back on by itself.

```bash
bin/snowflake.sh                      # default browser, capped at 256 KiB/s
bin/snowflake.sh --ratelimit 128k     # a lower cap
bin/snowflake.sh --list-browsers      # what was found
bin/snowflake.sh --browser chrome     # a specific browser
```

## In a separate Firefox

The launcher downloads and verifies a self-contained Firefox (about 90 MB,
asks first). Your own browsers are not affected. Snowflake starts without a
click, and logs are kept with users' IP addresses removed. When Tor's page
turns itself off at its daily reload, the launcher restarts Firefox to turn
it back on (not needed for `--extension`). On Linux this
needs a few common programs. If any are missing, the launcher lists the
packages to install.

```bash
bin/snowflake.sh --firefox                # the capped Snowflake page
bin/snowflake.sh --firefox --ratelimit 128k   # a lower cap, for metered connections
bin/snowflake.sh --firefox --info-page    # the same, with an explanation page
bin/snowflake.sh --extension              # Tor's Snowflake extension (no cap)
bin/snowflake.sh --firefox -q             # don't ask before downloading
```

For a spare machine left running: turn off sleep, and start it again after
a restart.

## As a page on your website

Visitors run a Snowflake in their own browser by opening the page.

```bash
bin/snowflake.sh --generate-site site     # just site/index.html
```

With a QR code of the address, for posters (needs `qrencode`):

```bash
tools/create_site_dist.sh --url https://example.org/ --out dist          # a folder
tools/create_site_dist.sh --url https://example.org/ --archive site.tgz  # or .zip
tools/create_site_dist.sh --url https://example.org/ --out dist \
    --apache-vhost example.org.conf                                       # plus an Apache vhost
```

- **GitHub Pages:** set the repository's **Settings → Pages → Source** to
  **GitHub Actions**, push, then run **Actions → Pages → Run workflow**
  (or `gh workflow run Pages`). `.github/workflows/pages.yml` tests, builds
  and publishes it. Pushes alone don't deploy.
- **Your own Apache server behind Cloudflare:** see
  [doc/MANUAL.md → Your own Apache server behind Cloudflare](doc/MANUAL.md#your-own-apache-server-behind-cloudflare).

## In a container, around the clock

Not part of this project: the Tor Project publishes a standalone Snowflake
proxy container. These are the commands from Tor's
[Docker setup guide](https://community.torproject.org/relay/setup/snowflake/standalone/docker/)
(needs Docker):

```bash
curl -fsSL -o docker-compose.yml "https://gitlab.torproject.org/tpo/anti-censorship/pluggable-transports/snowflake/-/raw/main/docker-compose.yml?ref_type=heads"
docker compose up -d snowflake-proxy
docker logs -f snowflake-proxy
```
