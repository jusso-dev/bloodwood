# Linux clients for interoperability tests. They are test tools only: nothing here ships.
FROM debian:13
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    adcli sssd-ad sssd-tools libnss-sss libpam-sss krb5-user libsasl2-modules-gssapi-mit ldap-utils \
    samba-common-bin samba smbclient winbind tdb-tools samba-dsdb-modules python3-samba dnsutils socat procps python3-ldap3 python3-impacket ca-certificates \
    && rm -rf /var/lib/apt/lists/*
