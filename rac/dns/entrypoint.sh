#!/bin/sh
# dnsmasq for the RAC cluster: authoritative for $RAC_DOMAIN using the
# short names in /etc/rac-hosts; everything else is forwarded to Docker's
# embedded resolver.
set -eu
DOMAIN="${RAC_DOMAIN:-example.info}"

exec dnsmasq \
  --keep-in-foreground \
  --log-facility=- \
  --no-hosts \
  --addn-hosts=/etc/rac-hosts \
  --expand-hosts \
  --domain="${DOMAIN}" \
  --local="/${DOMAIN}/" \
  --no-resolv \
  --server=127.0.0.11 \
  --bind-dynamic
