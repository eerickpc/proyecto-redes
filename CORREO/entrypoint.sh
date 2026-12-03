#!/bin/bash
set -e

DOMAIN="$MAIL_DOMAIN"

IFS=',' read -ra LIST <<< "$MAIL_USERS"
for entry in "${LIST[@]}"; do
  user="${entry%%:*}"
  pass="${entry#*:}"
  id "$user" >/dev/null 2>&1 || useradd -m -s /bin/bash "$user"
  echo "$user:$pass" | chpasswd
  cat > "/home/$user/.muttrc" <<MUTT
set from = "$user@$DOMAIN"
set imap_user = "$user"
set imap_pass = "$pass"
set folder = "imaps://localhost/"
set spoolfile = "+INBOX"
set record = "+Sent"
set postponed = "+Drafts"
set smtp_url = "smtp://$user@localhost:587/"
set smtp_pass = "$pass"
set editor = "nano"
MUTT
  chown "$user:$user" "/home/$user/.muttrc"
done

postconf -e \
  "myhostname = mail.$DOMAIN" \
  "mydomain = $DOMAIN" \
  "myorigin = \$mydomain" \
  "mydestination = \$myhostname, \$mydomain, localhost" \
  "inet_protocols = ipv4" \
  "maillog_file = /dev/stdout" \
  "mailbox_transport = lmtp:unix:private/dovecot-lmtp" \
  "smtpd_tls_cert_file = /etc/ssl/mail/mail.crt" \
  "smtpd_tls_key_file = /etc/ssl/mail/mail.key" \
  "smtpd_sasl_type = dovecot" \
  "smtpd_sasl_path = private/auth" \
  "smtpd_milters = inet:127.0.0.1:11120"

postconf -M "submission/inet=submission inet n - n - - smtpd"
postconf -P \
  "submission/inet/smtpd_tls_security_level=encrypt" \
  "submission/inet/smtpd_sasl_auth_enable=yes" \
  "submission/inet/smtpd_relay_restrictions=permit_sasl_authenticated,reject"
postconf -F "*/*/chroot = n"

spamd -d -u debian-spamd
spamass-milter -f -p inet:11120@127.0.0.1
dovecot
exec postfix start-fg
