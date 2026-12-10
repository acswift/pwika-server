#!/usr/bin/env bash

# vim: set foldmethod=marker fmr=\#—,\#\# :

#:::::::::::::::::::::::::::::::::::::::: install.sh
#
#   sets up a fresh Debian 13 server to host Pwika Cloud sites
#
#   run as root, from a clone of this repo:
#
#     EMAIL=name@example.com DOMAIN=example.com CLOUD=stable ./install.sh
#
#   EMAIL   used only by certbot: the contact address of the Let's Encrypt account
#   DOMAIN  the server's name, which it sends mail as: noreply@DOMAIN (see mail.md)
#   CLOUD   which Pwika Cloud to install:
#             stable    the stable branch, installed with pip
#             beta      the beta branch, installed with pip
#             maintain  a clone of beta in /opt/cloud that can be edited and
#                       pushed (needs a deploy key, see README)
#
#   safe to run again after fixing a failure: every step checks first

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VENV=/opt/venv/djangoEnv
TIMEZONE=Europe/Paris
LOG=/var/log/pwika-install.log

export DEBIAN_FRONTEND=noninteractive

#:::::::::::::::::::::::::::::::::::::::: functionality
#
#   bash needs a function defined before it is called, so main() reads
#   as the table of contents here, and the call is the last line of the file

main(){
  check_settings
  exec > >(tee -a "$LOG") 2>&1

  step "locale";            set_locale
  step "time zone";         set_time_zone
  step "upgrade";           upgrade_system
  step "packages";          install_packages
  step "limited user";      add_limited_user
  step "firewall";          set_up_firewall
  step "certbot";           register_certbot
  step "certificate keys";  set_key_type
  step "sftp";              set_up_sftp
  step "ssh keys only";     require_ssh_keys
  step "rsync daemon";      set_up_rsync
  step "nginx";             set_up_nginx
  step "uwsgi";             set_up_uwsgi
  step "mail";              set_up_mail
  step "python venv";       make_venv
  step "pwika cloud";       install_cloud

  step "done"
  echo "DKIM record to add to DNS (see mail.md):"
  echo
  echo "  TXT  $(selector)._domainkey.$DOMAIN"
  echo "  $(dkim_record)"
  echo
  echo "log: $LOG"
  echo "reboot now: ssh, locale and uwsgi changes take effect at the reboot"
}
##

#:::::::::::::::::::::::::::::::::::::::: main functions

#———————————————————————————————————————— check_settings
#
#   stops before touching anything if a setting is missing or wrong

check_settings(){
  [[ $EUID -eq 0 ]] || fail "run as root"
  [[ ${EMAIL:-} == *@* ]] || fail "EMAIL must be an email address"
  [[ -n ${DOMAIN:-} ]] || fail "DOMAIN is not set"
  case ${CLOUD:-} in
    stable|beta|maintain) ;;
    *) fail "CLOUD must be stable, beta or maintain" ;;
  esac
  grep -q '^VERSION_ID="13"' /etc/os-release || fail "expects Debian 13"
}
##
#———————————————————————————————————————— set_locale
#
#   avoids locale warnings at login when the Mac sends its own LC_* values

set_locale(){
  sed -i 's/^# *en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen
  locale-gen
  unset LC_CTYPE LC_ALL
  update-locale LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
}
##
#———————————————————————————————————————— set_time_zone

set_time_zone(){
  ln -sf "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime
  echo "$TIMEZONE" > /etc/timezone
  dpkg-reconfigure -f noninteractive tzdata
}
##
#———————————————————————————————————————— upgrade_system
#
#   --force-confdef  takes the default answer when a package asks about a config file
#   --force-confnew  otherwise takes the package's new version of the file

upgrade_system(){
  apt-get update
  apt-get dist-upgrade -y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confnew"
}
##
#———————————————————————————————————————— install_packages
#
#   postfix asks two questions while installing: the answers go in first

install_packages(){
  echo "postfix postfix/main_mailer_type string 'Internet Site'" | debconf-set-selections
  echo "postfix postfix/mailname string $DOMAIN" | debconf-set-selections

  apt-get install -y \
    git ufw rsync gettext \
    nginx certbot python3-certbot-nginx \
    uwsgi uwsgi-plugin-python3 \
    libpq-dev postgresql postgresql-contrib \
    virtualenvwrapper python3-venv \
    postfix mailutils opendkim opendkim-tools swaks
}
##
#———————————————————————————————————————— add_limited_user
#
#   owns /run/uwsgi (see uwsgi.service); each site runs as its own user,
#   set by uid in its /etc/uwsgi/sites/*.ini

add_limited_user(){
  mkdir -p /home_hidden
  id limited &> /dev/null || useradd -m -d /home_hidden/limited limited
  chown -R limited:limited /home
}
##
#———————————————————————————————————————— set_up_firewall

set_up_firewall(){
  ufw allow 22/tcp            # ssh
  ufw allow 80/tcp            # http
  ufw allow 443               # https
  ufw allow 873/tcp           # rsync daemon
  ufw allow out 25/tcp        # dkim email signing

  ufw default deny incoming
  ufw default allow outgoing
  ufw --force enable
}
##
#———————————————————————————————————————— register_certbot
#
#   registers an account with Let's Encrypt, no certificate yet
#   --no-eff-email  no promotional mail

register_certbot(){
  if [[ ! -d /etc/letsencrypt/accounts ]]; then
    certbot register -n --agree-tos --email "$EMAIL" --no-eff-email
  fi
}
##
#———————————————————————————————————————— set_key_type
#
#   certificates get P-384 keys instead of certbot's default, P-256, which
#   Google recommends leaving; certbot reads cli.ini every time it runs

set_key_type(){
  local line
  for line in "key-type = ecdsa" "elliptic-curve = secp384r1"; do
    grep -qxF "$line" /etc/letsencrypt/cli.ini 2> /dev/null || echo "$line" >> /etc/letsencrypt/cli.ini
  done
}
##
#———————————————————————————————————————— set_up_sftp
#
#   members of the group restricted get sftp only, locked in their home folder
#   https://linux.die.net/man/5/sshd_config

set_up_sftp(){
  chown root /home
  getent group restricted > /dev/null || groupadd restricted

  # Debian separates these words with tabs, hence [[:space:]]
  sed -i 's|^Subsystem[[:space:]]\+sftp[[:space:]]\+/usr/lib/openssh/sftp-server|Subsystem sftp internal-sftp|' /etc/ssh/sshd_config
  grep -q '^Subsystem sftp internal-sftp' /etc/ssh/sshd_config || fail "sftp Subsystem line not found in sshd_config"

  if ! grep -q '^Match Group restricted' /etc/ssh/sshd_config; then
    cat >> /etc/ssh/sshd_config <<'EOF'

Match Group restricted
    ChrootDirectory %h
    ForceCommand internal-sftp
    AllowTcpForwarding no
    X11Forwarding no
    PasswordAuthentication yes
EOF
  fi
}
##
#———————————————————————————————————————— require_ssh_keys
#
#   keys only, except the sftp accounts above
#   sshd_config.d is read before sshd_config, and the first value wins

require_ssh_keys(){
  cat > /etc/ssh/sshd_config.d/10-keys-only.conf <<'EOF'
PasswordAuthentication no
PermitRootLogin prohibit-password
EOF
  sshd -t || fail "sshd config has an error: fix it before rebooting"
}
##
#———————————————————————————————————————— set_up_rsync
#
#   rsyncd.scrt holds the rsync passwords: the daemon refuses it if others can read it
#   rsyncd.conf is only written once, since sites add their modules to it later

set_up_rsync(){
  touch /etc/rsyncd.scrt
  chmod 600 /etc/rsyncd.scrt

  if [[ ! -f /etc/rsyncd.conf ]]; then
    cat > /etc/rsyncd.conf <<'EOF'
log file = /opt/logs/rsyncd.log
pid file = /var/run/rsyncd.pid
lock file = /var/run/rsync.lock
EOF
  fi

  # older Debian started the daemon from this file, Debian 13 uses systemd
  if [[ -f /etc/default/rsync ]]; then
    sed -i 's/RSYNC_ENABLE=false/RSYNC_ENABLE=true/' /etc/default/rsync
  fi
  systemctl enable rsync
}
##
#———————————————————————————————————————— set_up_nginx
#
#   sendfile off: Django does the caching
#   remove-www redirects www.example.com to example.com

set_up_nginx(){
  sed -i 's/sendfile on;/sendfile off;/' /etc/nginx/nginx.conf

  cp "$REPO/remove-www" /etc/nginx/sites-available/
  ln -sf /etc/nginx/sites-available/remove-www /etc/nginx/sites-enabled/
  rm -f /etc/nginx/sites-enabled/default

  nginx -t
  systemctl enable nginx
}
##
#———————————————————————————————————————— set_up_uwsgi
#
#   emperor mode: one uwsgi runs every site it finds in /etc/uwsgi/sites

set_up_uwsgi(){
  mkdir -p /etc/uwsgi/sites /opt/logs
  cp "$REPO/uwsgi.service" /etc/systemd/system/
  systemctl daemon-reload
  systemctl enable uwsgi
}
##
#———————————————————————————————————————— set_up_mail
#
#   the server sends as DOMAIN and signs with DKIM; it takes no mail from outside
#   ipv4 only: the IPv6 address doesn't move in a Linode IP swap, so it would
#   need its own SPF and reverse DNS
#   mydestination keeps Debian's default, so mail to root stays on the server

set_up_mail(){
  hostnamectl set-hostname "$DOMAIN"
  echo "$DOMAIN" > /etc/mailname

  postconf -e \
    "myhostname = $DOMAIN" \
    "mydestination = \$myhostname, localhost.localdomain, localhost" \
    "inet_interfaces = loopback-only" \
    "inet_protocols = ipv4" \
    "milter_protocol = 6" \
    "milter_default_action = accept" \
    "smtpd_milters = inet:localhost:8891" \
    "non_smtpd_milters = inet:localhost:8891"

  cat > /etc/opendkim.conf <<EOF
Syslog            yes
SyslogSuccess     yes
Mode              sv
SubDomains        no
Canonicalization  relaxed/simple
OversignHeaders   From
Domain            $DOMAIN
Selector          $(selector)
KeyFile           /etc/dkimkeys/$(selector).private
InternalHosts     127.0.0.1, ::1, localhost
Socket            inet:8891@localhost
UserID            opendkim
UMask             007
PidFile           /run/opendkim/opendkim.pid
TrustAnchorFile   /usr/share/dns/root.key
AutoRestart       yes
AutoRestartRate   10/1h
EOF

  if [[ ! -f /etc/dkimkeys/$(selector).private ]]; then
    opendkim-genkey -b 2048 -D /etc/dkimkeys -s "$(selector)" -d "$DOMAIN"
    chown -R opendkim:opendkim /etc/dkimkeys
    chmod 700 /etc/dkimkeys
    chmod 600 /etc/dkimkeys/*.private
  fi

  systemctl restart opendkim postfix
}
##
#———————————————————————————————————————— make_venv
#
#   the .profile lines give root's shells the workon command;
#   this script calls the venv's pip directly, which needs no activating

make_venv(){
  if ! grep -q WORKON_HOME ~/.profile; then
    cat >> ~/.profile <<'EOF'
export WORKON_HOME=/opt/venv
export VIRTUALENVWRAPPER_PYTHON=/usr/bin/python3
source /usr/share/virtualenvwrapper/virtualenvwrapper.sh
EOF
  fi

  mkdir -p /opt/venv
  [[ -d $VENV ]] || python3 -m venv "$VENV"
  "$VENV/bin/pip" install wheel psycopg2-binary django django-ckeditor django-model-utils requests
}
##
#———————————————————————————————————————— install_cloud

install_cloud(){
  case $CLOUD in
    stable|beta)
      "$VENV/bin/pip" install "django-svija @ git+https://github.com/acswift/pwika-cloud.git@$CLOUD"
      ;;
    maintain)
      if [[ ! -d /opt/cloud ]]; then
        GIT_SSH_COMMAND="ssh -o StrictHostKeyChecking=accept-new" \
          git clone -b beta git@github.com:acswift/pwika-cloud.git /opt/cloud
      fi
      "$VENV/bin/pip" install -e /opt/cloud
      ;;
  esac
}
##

#:::::::::::::::::::::::::::::::::::::::: helpers

#———————————————————————————————————————— selector
#
#   names the DKIM key: the first part of DOMAIN, dns02 for dns02.pwika.com

selector(){
  echo "${DOMAIN%%.*}"
}
##
#———————————————————————————————————————— dkim_record
#
#   the public key as one line, from opendkim-genkey's quoted pieces

dkim_record(){
  grep -o '"[^"]*"' "/etc/dkimkeys/$(selector).txt" | tr -d '"\n'
}
##

#———————————————————————————————————————— step(name)

step(){
  printf '\n———————————————————— %s\n\n' "$1"
}
##
#———————————————————————————————————————— fail(message)

fail(){
  echo "install.sh: $1" >&2
  exit 1
}
##

#:::::::::::::::::::::::::::::::::::::::: fin

main "$@"

