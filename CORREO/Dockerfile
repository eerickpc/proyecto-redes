FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN echo "postfix postfix/main_mailer_type select Internet Site" | debconf-set-selections && \
    echo "postfix postfix/mailname string redes.local" | debconf-set-selections && \
    apt-get update && \
    apt-get install -y --no-install-recommends \
        postfix \
        dovecot-core dovecot-imapd dovecot-lmtpd dovecot-sieve \
        spamassassin spamc spamd spamass-milter \
        mutt s-nail swaks \
        openssl ca-certificates procps nano less && \
    rm -rf /var/lib/apt/lists/*

RUN sa-update -v || true

COPY config/dovecot.conf /etc/dovecot/dovecot.conf
COPY config/spam.sieve   /etc/dovecot/sieve/spam.sieve
COPY entrypoint.sh       /entrypoint.sh
COPY pruebas.sh          /usr/local/bin/pruebas.sh

RUN sievec /etc/dovecot/sieve/spam.sieve && \
    ln -sf /usr/bin/s-nail /usr/bin/mail && \
    chmod +x /entrypoint.sh /usr/local/bin/pruebas.sh

EXPOSE 25 587 143 993

ENTRYPOINT ["/entrypoint.sh"]
