FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN echo "postfix postfix/main_mailer_type select Internet Site" | debconf-set-selections && \
    echo "postfix postfix/mailname string redes.local" | debconf-set-selections && \
    apt-get update && \
    apt-get install -y --no-install-recommends \
        postfix \
        dovecot-imapd dovecot-lmtpd dovecot-sieve \
        spamassassin spamc spamd spamass-milter \
        mutt nano openssl ca-certificates && \
    rm -rf /var/lib/apt/lists/*

RUN sa-update || true

RUN mkdir -p /etc/ssl/mail && \
    openssl req -x509 -nodes -newkey rsa:2048 -days 3650 -subj "/CN=mail" \
        -addext "subjectAltName=DNS:localhost,DNS:mailserver" \
        -keyout /etc/ssl/mail/mail.key -out /etc/ssl/mail/mail.crt && \
    cp /etc/ssl/mail/mail.crt /usr/local/share/ca-certificates/ && \
    update-ca-certificates

COPY config/dovecot.conf /etc/dovecot/dovecot.conf
COPY config/spam.sieve /etc/dovecot/sieve/spam.sieve
COPY entrypoint.sh /entrypoint.sh
COPY pruebas.sh /usr/local/bin/pruebas.sh

RUN sievec /etc/dovecot/sieve/spam.sieve && \
    chmod +x /entrypoint.sh /usr/local/bin/pruebas.sh

EXPOSE 25 587 993

ENTRYPOINT ["/entrypoint.sh"]
