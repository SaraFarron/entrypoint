#!/bin/sh
# Outbound-only mail for the apps. Postfix delivers straight to each recipient's
# mail server and opendkim signs every message. Nothing is published on the host,
# so only containers on the proxy network can submit mail.
set -eu

: "${DOMAIN:?set DOMAIN in .env}"
HOST="mail.$DOMAIN"
KEYS=/etc/opendkim/keys

# The key lives in a volume, so it is generated once and survives restarts.
if [ ! -f "$KEYS/mail.private" ]; then
  mkdir -p "$KEYS"
  opendkim-genkey -b 2048 -d "$DOMAIN" -s mail -D "$KEYS"
  chown -R opendkim:opendkim "$KEYS"
  echo "Generated DKIM key. Publish it with: docker compose exec smtp cat $KEYS/mail.txt" >&2
fi

echo "$DOMAIN" > /etc/mailname

# mynetworks_style=subnet trusts the proxy network Postfix is attached to. The
# Debian default hard-codes localhost only, so it is commented out here.
postconf -e \
  "myhostname = $HOST" \
  "mydomain = $DOMAIN" \
  "myorigin = \$mydomain" \
  "inet_protocols = ipv4" \
  "mynetworks_style = subnet" \
  "always_add_missing_headers = yes" \
  "smtpd_milters = inet:127.0.0.1:8891" \
  "non_smtpd_milters = inet:127.0.0.1:8891" \
  "milter_default_action = tempfail" \
  "maillog_file = /dev/stdout"
postconf -# mynetworks

# opendkim signs only mail from InternalHosts. Mail from the apps is not from
# localhost, so trust the same networks Postfix trusts.
cat > /etc/opendkim.conf <<EOF
Domain          $DOMAIN
Selector        mail
KeyFile         $KEYS/mail.private
Socket          inet:8891@127.0.0.1
InternalHosts   $(postconf -h mynetworks | tr ' ' ',')
UserID          opendkim
Mode            s
Canonicalization relaxed/simple
Syslog          no
EOF

# A stale pid file from a previous container would block startup.
rm -f /var/spool/postfix/pid/master.pid

# Foreground mode keeps opendkim's log lines on stderr, which docker logs shows.
opendkim -f -x /etc/opendkim.conf &
exec postfix start-fg
