#!/bin/bash
IFS=',' read -ra LIST <<< "$MAIL_USERS"
U1="${LIST[0]%%:*}"
U2="${LIST[1]%%:*}"
U3="${LIST[2]%%:*}"

echo "Hola $U2, este correo se envio desde la terminal" | \
  su - "$U1" -c "mutt -s 'Prueba terminal' $U2@$MAIL_DOMAIN"

echo "XJS*C4JDBQADN1.NSBN3*2IDNEN*GTUBE-STANDARD-ANTI-UBE-TEST-EMAIL*C.34X" | \
  su - "$U1" -c "mutt -s 'Prueba spam' $U3@$MAIL_DOMAIN"
