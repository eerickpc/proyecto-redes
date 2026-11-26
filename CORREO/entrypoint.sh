#!/bin/bash
set -e

DOMAIN="${MAIL_DOMAIN:-redes.local}"
HOST="mail.${DOMAIN}"
# Formato: usuario:contraseña,usuario:contraseña,...
USERS="${MAIL_USERS:?Define MAIL_USERS en el archivo .env}"

echo "==> Dominio: ${DOMAIN}  Host: ${HOST}"

mkdir -p /etc/ssl/mail
if [ ! -f /etc/ssl/mail/mail.crt ]; then
  echo "==> Generando certificado TLS autofirmado"
  openssl req -x509 -nodes -newkey rsa:2048 -days 3650 \
    -keyout /etc/ssl/mail/mail.key -out /etc/ssl/mail/mail.crt \
    -subj "/CN=${HOST}" \
    -addext "subjectAltName=DNS:${HOST},DNS:mailserver,DNS:localhost,IP:127.0.0.1" 2>/dev/null
  chmod 600 /etc/ssl/mail/mail.key
fi

cp /etc/ssl/mail/mail.crt /usr/local/share/ca-certificates/mail.crt
update-ca-certificates >/dev/null 2>&1

IFS=',' read -ra LIST <<< "$USERS"
for entry in "${LIST[@]}"; do
  user="${entry%%:*}"
  pass="${entry#*:}"
  if ! id "$user" >/dev/null 2>&1; then
    if [ -d "/home/$user" ]; then
      useradd -M -d "/home/$user" -s /bin/bash "$user"
      chown -R "$user:$user" "/home/$user"
    else
      useradd -m -s /bin/bash "$user"
    fi
  fi
  echo "${user}:${pass}" | chpasswd
  echo "==> Cuenta: ${user}@${DOMAIN}"
  cat > "/home/$user/.muttrc" <<EOF
set realname    = "${user}"
set from        = "${user}@${DOMAIN}"
set use_from    = yes
set imap_user   = "${user}"
set imap_pass   = "${pass}"
set folder      = "imaps://localhost:993/"
set spoolfile   = "+INBOX"
set record      = "+Sent"
set postponed   = "+Drafts"
set trash       = "+Trash"
set smtp_url    = "smtp://${user}@localhost:587/"
set smtp_pass   = "${pass}"
set ssl_starttls = yes
set ssl_force_tls = yes
set ssl_ca_certificates_file = /etc/ssl/certs/ca-certificates.crt
set imap_check_subscribed
set mail_check  = 30
set editor      = "nano"
mailboxes +INBOX +Sent +Drafts +Junk +Trash
EOF
  echo "set from=\"${user}@${DOMAIN}\"" > "/home/$user/.mailrc"
  chown "$user:$user" "/home/$user/.muttrc" "/home/$user/.mailrc"
  chmod 600 "/home/$user/.muttrc"
done

FIRST_USER="${LIST[0]%%:*}"
cat > /etc/aliases <<EOF
postmaster: root
abuse: root
root: ${FIRST_USER}
EOF
newaliases

echo "${DOMAIN}" > /etc/mailname
postconf -e \
  "compatibility_level = 3.6" \
  "myhostname = ${HOST}" \
  "mydomain = ${DOMAIN}" \
  "myorigin = \$mydomain" \
  "mydestination = \$myhostname, \$mydomain, localhost.\$mydomain, localhost" \
  "inet_interfaces = all" \
  "inet_protocols = ipv4" \
  "mynetworks = 127.0.0.0/8" \
  "maillog_file = /dev/stdout" \
  "smtpd_banner = \$myhostname ESMTP" \
  "message_size_limit = 26214400" \
  "mailbox_transport = lmtp:unix:private/dovecot-lmtp" \
  "smtpd_tls_cert_file = /etc/ssl/mail/mail.crt" \
  "smtpd_tls_key_file = /etc/ssl/mail/mail.key" \
  "smtpd_tls_security_level = may" \
  "smtpd_tls_auth_only = yes" \
  "smtp_tls_security_level = may" \
  "smtpd_sasl_type = dovecot" \
  "smtpd_sasl_path = private/auth" \
  "smtpd_sasl_auth_enable = yes" \
  "smtpd_helo_required = yes" \
  "smtpd_relay_restrictions = permit_mynetworks, permit_sasl_authenticated, reject_unauth_destination" \
  "smtpd_recipient_restrictions = reject_non_fqdn_recipient, reject_unknown_recipient_domain, permit_mynetworks, permit_sasl_authenticated, reject_unauth_destination" \
  "milter_default_action = accept" \
  "milter_protocol = 6" \
  "smtpd_milters = inet:127.0.0.1:11120" \
  "non_smtpd_milters = inet:127.0.0.1:11120"

postconf -M "submission/inet=submission inet n - n - - smtpd"
postconf -P \
  "submission/inet/syslog_name=postfix/submission" \
  "submission/inet/smtpd_tls_security_level=encrypt" \
  "submission/inet/smtpd_sasl_auth_enable=yes" \
  "submission/inet/smtpd_client_restrictions=permit_sasl_authenticated,reject" \
  "submission/inet/smtpd_relay_restrictions=permit_sasl_authenticated,reject" \
  "submission/inet/smtpd_recipient_restrictions=permit_sasl_authenticated,reject"

postconf -F "*/*/chroot = n"

echo "==> Iniciando SpamAssassin (spamd)"
mkdir -p /var/lib/spamassassin
chown -R debian-spamd:debian-spamd /var/lib/spamassassin 2>/dev/null || true
spamd --create-prefs --max-children=3 --listen=127.0.0.1:783 \
  --helper-home-dir=/var/lib/spamassassin -u debian-spamd \
  --syslog=stderr --pidfile=/run/spamd.pid &

for i in $(seq 1 30); do
  spamc -K >/dev/null 2>&1 && break
  sleep 1
done

echo "==> Iniciando spamass-milter"
mkdir -p /var/lib/spamass-milter && chown spamass-milter: /var/lib/spamass-milter
runuser -u spamass-milter -- spamass-milter -p inet:11120@127.0.0.1 &

echo "==> Iniciando Dovecot"
sed -i "s/__DOMAIN__/${DOMAIN}/" /etc/dovecot/dovecot.conf
dovecot

echo "==> Iniciando Postfix"
postfix check
exec postfix start-fg
