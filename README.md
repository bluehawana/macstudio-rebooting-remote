# Mac Studio Unattended Power-Loss Recovery

**Problem.** Two Mac Studio M2 Max servers in the server room run Ollama LLMs
used by chatbots and AI agents. After an electricity outage, someone has to
physically walk into the room to unlock them and start services. We want the
Macs to come back by themselves when power returns.

**What this package does.** One installer per Mac that:

1. Configures `pmset` so the Mac powers on automatically when AC returns and
   never sleeps.
2. Enables macOS auto-login so no keyboard is needed at the login screen.
3. Runs Ollama as a system `LaunchDaemon`, bound to `0.0.0.0:11434`, that
   restarts itself on crash.
4. Preloads your chosen models into RAM on boot so the first chatbot request
   does not cold-load for 20–40 seconds.
5. Runs a watchdog every 60 seconds that kicks Ollama if it stops answering.

**Still manual (for now).** VPN auto-connect is not yet scripted —
we need to know which VPN client is installed before writing it.

---

## Prerequisites

On each Mac Studio, before running the installer:

- [ ] **FileVault is OFF.** Check in *System Settings → Privacy & Security →
      FileVault*. If it says "FileVault is turned on for the disk …", click
      **Turn Off…** and wait for decryption to finish (can take hours on a 2 TB
      drive — do this outside business hours).
- [ ] **Ollama is installed.** Verify with `ollama --version`. If missing,
      install from <https://ollama.com/download>.
- [ ] **The models you want are pulled.** For each model in your warmup list:
      `ollama pull llama3.1:8b` etc. The installer preloads only what is
      already pulled.
- [ ] **You know the macOS account name** that owns `~/.ollama/models`
      (check with `whoami` while logged in as that user).
- [ ] **The Mac has a static/reserved LAN IP** or DHCP reservation so
      chatbots can always reach it on `<mac-studio-ip>:11434` (Ollama listens on `0.0.0.0`).

---

## Deployment — step by step

Do this on **each** Mac Studio. Takes ~5 minutes per machine.

### 1. Copy the package to the Mac Studio

From your laptop:

```bash
git clone https://github.com/bluehawana/macstudio-rebooting-remote.git
scp -r macstudio-rebooting-remote <macuser>@<mac-studio-ip>:/tmp/
```

Or, directly on the Mac Studio (if it has internet):

```bash
cd /tmp
git clone https://github.com/bluehawana/macstudio-rebooting-remote.git
cd macstudio-rebooting-remote
```

### 2. Edit the three config lines

Open `install.sh` and change the three values at the top:

```bash
MAC_USER="youruser"                            # the macOS account that owns ~/.ollama/models
WARMUP_MODELS="llama3.1:8b qwen2.5:14b"        # models to preload (space-separated)
OLLAMA_PORT="11434"                            # change only if you need a non-default port
```

Leave `WARMUP_MODELS` empty (`""`) if you do not want anything preloaded.

### 3. Run the installer

```bash
sudo MAC_USER_PASSWORD='the-account-password' ./install.sh
```

Why the `MAC_USER_PASSWORD` env var? macOS needs the password to enable
auto-login. If you leave it off, everything else installs and you set
auto-login manually later in *System Settings → Users & Groups → Automatically
log in as…*.

What you should see:

```
==> Using ollama at /opt/homebrew/bin/ollama
==> Setting pmset: auto power-on after outage, no sleep, wake-on-network
==> Attempting to enable auto-login for 'youruser'
==> Installing helper scripts to /usr/local/macstudio
==> Writing LaunchDaemons to /Library/LaunchDaemons
==> Loading daemons
==> Waiting up to 30s for Ollama to answer on port 11434
==> Ollama is responding. Models currently available:
   - llama3.1:8b
   - qwen2.5:14b
```

### 4. Verify from another machine on the LAN

From your laptop:

```bash
curl http://<mac-studio-ip>:11434/api/tags
```

You should get JSON listing the models. If you get a connection refused:

- Double-check the IP.
- On the Mac Studio, confirm Ollama is running:
  `sudo launchctl print system/com.macstudio.ollama | head -20`
- Check the log: `sudo tail /var/log/macstudio-ollama.log`

### 5. Test the full power-cycle recovery

**This is the important step — it proves the whole chain works without human
touch.**

On the Mac Studio:

```bash
sudo shutdown -r now
```

Start a stopwatch. Watch from your laptop:

```bash
while true; do
  curl -sf --max-time 2 http://<mac-studio-ip>:11434/api/tags \
    && echo "UP at $(date)" && break
  sleep 2
done
```

On Apple Silicon with SSD this should come back in **1–2 minutes**. If it
does not come back, investigate (see Troubleshooting below).

To simulate a real power cut — pull the AC cable, wait 30 seconds, plug back
in. The Mac should boot itself.

---

## What gets installed where

| Path | Purpose |
| --- | --- |
| `/Library/LaunchDaemons/com.macstudio.ollama.plist` | Ollama service |
| `/Library/LaunchDaemons/com.macstudio.warmup.plist` | Boot-time model preload |
| `/Library/LaunchDaemons/com.macstudio.watchdog.plist` | 60s health check |
| `/usr/local/macstudio/bin/ollama-warmup.sh` | Warmup script |
| `/usr/local/macstudio/bin/ollama-watchdog.sh` | Watchdog script |
| `/usr/local/macstudio/etc/config` | Generated settings (MAC_USER, port, models) |
| `/var/log/macstudio-ollama.log` | Ollama stdout/stderr |
| `/var/log/macstudio-warmup.log` | Warmup run log |
| `/var/log/macstudio-watchdog.log` | Watchdog events |

`pmset` settings are system-wide, visible with `pmset -g`.

---

## Day-to-day operations

### Check that everything is running

```bash
sudo launchctl list | grep macstudio
```

You should see three entries, all with PID (not `-`) for `ollama` and
`watchdog`. `warmup` runs once and exits, so it will show PID `-` after the
first boot — that is normal.

### Tail the logs live

```bash
tail -f /var/log/macstudio-ollama.log
tail -f /var/log/macstudio-warmup.log
tail -f /var/log/macstudio-watchdog.log
```

### Change which models are preloaded

Edit `/usr/local/macstudio/etc/config`, change the `WARMUP_MODELS` line, then:

```bash
sudo launchctl kickstart -k system/com.macstudio.warmup
```

### Add a new model

```bash
ollama pull mistral:7b
sudo vi /usr/local/macstudio/etc/config    # add it to WARMUP_MODELS
sudo launchctl kickstart -k system/com.macstudio.warmup
```

### Restart Ollama manually

```bash
sudo launchctl kickstart -k system/com.macstudio.ollama
```

### Stop / disable everything temporarily

```bash
sudo launchctl bootout system/com.macstudio.watchdog
sudo launchctl bootout system/com.macstudio.warmup
sudo launchctl bootout system/com.macstudio.ollama
```

To re-enable, re-run `sudo ./install.sh` or `launchctl bootstrap` each plist.

### Remove everything

```bash
cd /tmp/macstudio-rebooting-remote
sudo ./uninstall.sh
```

This removes the LaunchDaemons and `/usr/local/macstudio`. It does **not**
revert `pmset` settings (they are harmless) or turn off auto-login.

---

## Troubleshooting

**Mac does not power on when AC returns.**
Verify `pmset -g | grep autorestart` shows `1`. On some Mac Studios the setting
lives in EFI and may need to be re-applied after an OS update:
`sudo pmset -a autorestart 1`.

**Ollama is running but returns no models.**
The daemon runs as `MAC_USER`, so it reads that user's `~/.ollama/models`.
If models were pulled while logged in as a different user, they will not be
visible. Re-pull as the configured user:
`sudo -u youruser ollama pull llama3.1:8b`.

**Watchdog log shows frequent kickstarts.**
Ollama is crashing — look in `/var/log/macstudio-ollama.log` for the reason.
Most common: out of memory (reduce model size or `WARMUP_MODELS` count),
or port 11434 already bound by a rogue process.

**Auto-login is not happening.**
Open *System Settings → Users & Groups → Automatically log in as…* and pick
the user manually. This only works when FileVault is off.

**Ollama takes a long time on first request after boot.**
Check `/var/log/macstudio-warmup.log` — if warmup failed (e.g., model not
pulled), each first request pays the cold-load cost. Fix by pulling the
model, then `launchctl kickstart -k system/com.macstudio.warmup`.

---

## What is not yet automated

**VPN auto-connect.** After boot, whichever VPN or network login shows
up on the Mac Studio screen still needs credentials. Scripting this depends on
which VPN client is installed, for example:

- Cisco AnyConnect / Cisco Secure Client
- Palo Alto GlobalProtect
- Tailscale
- OpenVPN / Tunnelblick
- macOS built-in VPN (IKEv2 / L2TP) — *System Settings → VPN*
- Something else (captive portal? 802.1X Wi-Fi?)

Once confirmed, a fourth LaunchDaemon (for example `com.macstudio.vpn.plist`)
could auto-dial it on boot, removing the last manual step.

---

## File layout

```
macstudio-rebooting-remote/
├── README.md                   # this file
├── install.sh                  # one-shot installer (sudo)
├── uninstall.sh                # clean removal (sudo)
└── bin/
    ├── ollama-warmup.sh        # boot-time model preload
    └── ollama-watchdog.sh      # 60s health check
```
