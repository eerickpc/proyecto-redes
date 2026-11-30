#!/bin/bash
DOMAIN="${MAIL_DOMAIN:-redes.local}"
IFS=',' read -ra LIST <<< "$MAIL_USERS"
U1="${LIST[0]%%:*}"; P1="${LIST[0]#*:}"
U2="${LIST[1]%%:*}"
U3="${LIST[2]%%:*}"

ok()   { echo -e "  \e[32m[OK]\e[0m $1"; }
fail() { echo -e "  \e[31m[FALLA]\e[0m $1"; }

echo "== 1. Servicios en ejecución"
for p in master dovecot spamd spamass-milter; do
  pgrep -x "$p" >/dev/null || pgrep -f "$p" >/dev/null && ok "$p" || fail "$p"
done

echo "== 2. Cuentas de correo"
for u in "$U1" "$U2" "$U3"; do
  doveadm user "$u" >/dev/null 2>&1 && ok "$u@$DOMAIN" || fail "$u@$DOMAIN"
done

echo "== 3. Antispam (SpamAssassin con GTUBE)"
GTUBE='XJS*C4JDBQADN1.NSBN3*2IDNEN*GTUBE-STANDARD-ANTI-UBE-TEST-EMAIL*C.34X'
printf "Subject: test\n\n%s\n" "$GTUBE" | spamc -c >/dev/null && fail "GTUBE no detectado" || ok "spamc detecta GTUBE como spam"

echo "== 4. Envío desde terminal (MUA 'mail' -> MTA -> MDA)"
TAG="prueba-$(date +%s)"
echo "Hola $U2, este correo fue enviado desde la terminal." | \
  su - "$U1" -c "s-nail -s 'Correo normal $TAG' $U2@$DOMAIN"
printf "Este es un correo de prueba de spam.\n\n%s\n" "$GTUBE" | \
  su - "$U1" -c "s-nail -s 'Correo SPAM $TAG' $U3@$DOMAIN"

echo "== 5. Envío autenticado por el MSA (587 + STARTTLS) con swaks"
swaks --server localhost --port 587 --tls \
  --auth LOGIN --auth-user "$U1" --auth-password "$P1" \
  --from "$U1@$DOMAIN" --to "$U3@$DOMAIN" \
  --header "Subject: Correo via MSA $TAG" --body "Enviado por el puerto 587" >/dev/null 2>&1 \
  && ok "MSA acepta envío autenticado" || fail "MSA rechazó el envío"

echo "== 6. El MSA rechaza envíos sin autenticación"
swaks --server localhost --port 587 --tls --from x@x.com --to "$U2@$DOMAIN" \
  --body "sin auth" >/dev/null 2>&1 && fail "aceptó sin autenticar" || ok "rechazado sin autenticar"

sleep 4
echo "== 7. Verificación de entrega en los buzones (IMAP/Maildir)"
doveadm search -u "$U2" mailbox INBOX subject "Correo normal $TAG" | grep -q . \
  && ok "$U2 recibió el correo normal en INBOX" || fail "$U2 no tiene el correo en INBOX"
doveadm search -u "$U3" mailbox Junk subject "Correo SPAM $TAG" | grep -q . \
  && ok "$U3 recibió el SPAM en la carpeta Junk" || fail "el spam no llegó a Junk"
doveadm search -u "$U3" mailbox INBOX subject "Correo via MSA $TAG" | grep -q . \
  && ok "$U3 recibió el correo enviado por el MSA" || fail "$U3 no recibió el correo del MSA"

echo
echo "Cabeceras antispam del mensaje SPAM:"
doveadm fetch -u "$U3" hdr mailbox Junk subject "Correo SPAM $TAG" | grep -i '^X-Spam' | head -5
echo
echo "Ahora entra a http://localhost:8080 como $U2 y revisa 'Correo normal $TAG'."
