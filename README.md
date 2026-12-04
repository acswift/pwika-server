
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

</details><details><summary>DNS</summary>

### DNS

The server's own records go in the DNS zone of the main domain: for `dns02.pwika.com`, in **Domains › pwika.com** at [Linode](https://cloud.linode.com/domains). Names there are relative to the zone, and values go in without quotes.

In the table, `dns02` stands for the first part of `DOMAIN` and `000.000.000.000` for the server's IPv4 address:

| type | name | value |
|---|---|---|
| A | `dns02` | `000.000.000.000` |
| TXT | `dns02` | `v=spf1 ip4:000.000.000.000 -all` |
| TXT | `dns02._domainkey.dns02` | printed at the end of install.sh, or see below |
| TXT | `_dmarc.dns02` | `v=DMARC1; p=quarantine; rua=mailto:name+server+dmarc@example.com; adkim=r; aspf=r` |

The DKIM value as one line, ready to paste:
```
# on server
grep -o '"[^"]*"' /etc/dkimkeys/*.txt | tr -d '"\n'; echo
```
Once the A record resolves, set the **reverse DNS** of the address to the server's name: `Linodes` › the server › `Network` › the IPv4 address's `•••` › `Edit RDNS`. Receiving mail servers check that the address's name matches the name the server greets them with.

To check (from any computer; changes can take a while to show up):
```
dig +short A dns02.pwika.com
dig +short TXT dns02.pwika.com
dig +short TXT dns02._domainkey.dns02.pwika.com
dig +short TXT _dmarc.dns02.pwika.com
dig +short -x 000.000.000.000
```
The A record also stops sudo's `unable to resolve host` warning.

What each record is for, and how to test the mail: [mail.md](mail.md).

----------

</details>

Continue to [email setup](mail.md).

