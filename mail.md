
<!-- vim: set foldmethod=marker fmr=###,--- :-->

### Mail

Each server sends mail — contact forms, notifications — as `noreply@` its own name, for example `noreply@dns02.pwika.com`. It takes no mail from outside.

[install.sh](install.sh) sets up Postfix and OpenDKIM and makes the DKIM key, using `DOMAIN` as the server's name. What's left is DNS, and telling the sites to send.

#### Why each server has its own name

The server's name, its reverse DNS, the name Postfix greets other servers with, the DKIM domain and the From address are all the same, which is what receiving servers check.

The main domain's own records (pwika.com's mail goes through Google) stay untouched, and a server that gets marked as a spammer only affects its own name.

The DKIM **selector** is just a word naming the key: install.sh uses the first part of `DOMAIN`, so `dns02` for `dns02.pwika.com`.

---
<details><summary>DNS Records</summary>

### DNS Records

In the DNS zone of the main domain (at Linode, names are relative to it, and values go in without quotes):

| type | name | value |
|---|---|---|
| A | `dns02` | the server's IPv4 address |
| TXT | `dns02` | `v=spf1 ip4:000.000.000.000 -all` |
| TXT | `dns02._domainkey.dns02` | printed at the end of install.sh, or `cat /etc/dkimkeys/*.txt` |
| TXT | `_dmarc.dns02` | `v=DMARC1; p=quarantine; rua=mailto:name+server+dmarc@example.com; adkim=r; aspf=r` |

Then set the **reverse DNS** of the IPv4 address to the server's name: at Linode, `Network` › the address's `•••` › `Edit RDNS`. Linode only accepts it once the A record resolves.

Notes:
- the server only sends over IPv4, so no AAAA or `ip6:` is needed
- SPF: list both addresses during a Linode IP swap, and remove the old one afterwards
- `-all` → mail from any other address fails SPF
- `p=quarantine` → mail failing DKIM and SPF goes to spam; switch to `p=reject` once everything works
- `rua` is where daily DMARC reports are sent

----------

</details><details><summary>Sites</summary>

### Sites

A site sends from `noreply@` its **mail server** setting (`mail_srv`, in the site's Control settings). Set it to the server's name, `dns02.pwika.com`. When it's empty the site sends nothing.

----------

</details><details><summary>Testing</summary>

### Testing

Send a test message:
```
swaks --to EMAIL --from noreply@$(hostname)
```
Check that the queue has emptied:
```
mailq
```
In Gmail, open the message, then `⋮` › `Show original`. The summary at the top should show:
```
SPF:   PASS
DKIM:  PASS
DMARC: PASS
```
DNS changes can take a few hours to be seen everywhere.

----------

</details><details><summary>Debugging</summary>

### Debugging

Follow the logs live (send with `swaks` in another window):
```
journalctl -f -t postfix/smtp -t postfix/qmgr -t postfix/pickup -t postfix/cleanup -t opendkim
```
Every message should get a line `DKIM-Signature field added (s=dns02, d=dns02.pwika.com)`.

Outgoing port 25 is blocked on new Linode accounts until support opens it. To check:
```
timeout 5 bash -c '</dev/tcp/gmail-smtp-in.l.google.com/25' && echo open || echo blocked
```
----------

</details><details><summary>Changing the Server's Name</summary>

### Changing the Server's Name

Run install.sh again with the new `DOMAIN`. It renames the server, updates Postfix and OpenDKIM, and makes a key for the new selector. Then add the new DNS records and update the sites' mail server setting.

---

</details>

