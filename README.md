
<!-- vim: set foldmethod=marker fmr=###,--- :-->

[banner]: https://raw.githubusercontent.com/acswift/pwika/refs/heads/master/images/github_banner.png "Pwika: SVG-based websites built in Adobe Illustrator"

![Pwika: SVG-based websites built in Adobe Illustrator][banner]

### Pwika Server Setup

---

<details><summary>Initial Build</summary>

### Initial Build

- start with blank Debian 13 image at [akamai](https://cloud.linode.com)  
  go to `•••` › `rebuild` to reinitialize an existing server
- use `Shared CPU` / `Nanode 1GB`
- get a password from [files.pwika.com/passwords](https://files.pwika.com/passwords)
- don't include SSH keys
- uncheck "Disk Encryption"
- requires 1 minute to start up

This step is necessary even when rebuilding an existing server:
```
# on local computer
ssh-copy-id root@000.000.000.000
```
A **dev server** (`CLOUD=maintain`, below) pushes to Pwika Cloud, so it needs a deploy key:
```
# on server
ssh-keygen -t ed25519 -C "pwika-cloud deploy key, SERVERNAME" -N "" -f ~/.ssh/id_ed25519
cat ~/.ssh/id_ed25519.pub
```
Paste the key into [pwika-cloud › Settings › Deploy keys](https://github.com/acswift/pwika-cloud/settings/keys) and check **Allow write access**. A deploy key works for that one repo only. After a rebuild, delete the old one there first.

A production server needs no GitHub key: it only reads public repos over https.
```
# on server
apt update -y
apt-get install -y git
```
### Set up Git and bash profiles at this time.

----------

</details><details><summary>Installation</summary>

### Installation

Clone this repo on the server, `stable` or `beta`:
```
git clone -b stable https://github.com/acswift/pwika-server.git /opt/server
```
Run [install.sh](install.sh) with three settings (takes about 4 minutes):
```
cd /opt/server
EMAIL=name+server+certbot@example.com DOMAIN=example.com CLOUD=stable ./install.sh
reboot
```
| setting | meaning |
|---|---|
| `EMAIL` | used only by certbot: the contact address of the server's Let's Encrypt account |
| `DOMAIN` | the domain Postfix sends mail as |
| `CLOUD` | `stable` or `beta`: installs that branch of [Pwika Cloud](https://github.com/acswift/pwika-cloud) with pip<br>`maintain`: clones `beta` to `/opt/cloud` so changes can be pushed from the server (needs a deploy key, see Initial Build) |

Everything here runs as root: logins are SSH-key only (password login stays on for the chrooted SFTP accounts).

The script stops at the first error and can be run again once it's fixed. Its output is also saved in `/var/log/pwika-install.log`.

----------

</details>

Continue to [email setup](mail.md).

