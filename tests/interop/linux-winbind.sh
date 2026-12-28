#!/bin/bash
# Runs inside the client container. Samba joins as a domain member and winbind works through its
# Netlogon secure channel. The lab needs LAB_SETTINGS=allow_netlogon=true. With KERBEROS_CHANNEL=1
# the channel rests on Kerberos instead, and the lab needs LAB_SETTINGS=netlogon_kerberos=true.
. "$(dirname "$0")/linux-common.sh"
S=dc1.$DOMAIN
cat > /etc/samba/smb.conf <<CONF
[global]
  security = ads
  realm = $REALM
  workgroup = CORP
  netbios name = CLIENT1
  kerberos method = secrets and keytab
  # Without this, Samba 4.22 looks the keytab's names up by IP address, where Kerberos cannot work.
  sync machine password to keytab = /etc/krb5.keytab:account_name:spn_prefixes=host:machine_password
  client use krb5 netlogon = $([ -n "${KERBEROS_CHANNEL:-}" ] && echo yes || echo no)
  winbind enum users = yes
  winbind enum groups = yes
  winbind use default domain = yes
  idmap config * : backend = tdb
  idmap config * : range = 3000-7999
  idmap config CORP : backend = rid
  idmap config CORP : range = 100000-199999
  template shell = /bin/bash
CONF
mkdir -p /var/lib/samba/private /run/samba
export S
check "net ads join makes a member of this machine" bash -c "net ads join -U 'administrator%$PASSWORD' --use-kerberos=required"
check "the join passes Samba's own test" net ads testjoin
winbindd -D ${WB_DEBUG:-} && sleep 3
check "winbindd answers" wbinfo -p
check "the secure channel works" wbinfo -t
check "winbind knows the domain" bash -c "wbinfo --own-domain | grep -q CORP && wbinfo -D CORP | grep -qi '$DOMAIN'"
check "winbind lists users and groups" bash -c "wbinfo -u | grep -q '^ann\$' && wbinfo -g | grep -q '^staff\$'"
check "winbind turns names into SIDs and back" bash -c "X=\$(wbinfo -n ann | cut -d' ' -f1) && wbinfo -s \$X | grep -qi 'CORP.ann'"
check "winbind lists a user's groups" bash -c "X=\$(wbinfo -n ann | cut -d' ' -f1); Y=\$(wbinfo -n staff | cut -d' ' -f1); wbinfo --user-sids=\$X | grep -q \$Y"
check "winbind signs a user in with Kerberos" bash -c "wbinfo -K 'ann%New-Gum-Leaf-99' | grep -q 'succeeded'"
check "winbind refuses a wrong password" bash -c "! wbinfo -K 'ann%wrong-one' | grep -q 'succeeded'"
check "winbind finds the domain controller" bash -c "wbinfo --dsgetdcname=$DOMAIN | grep -qi dc1"
check "the machine changes its password over the channel" wbinfo -c
check "the secure channel works after the change" wbinfo -t
check "Kerberos works with the new machine password" bash -c "net ads testjoin && net ads changetrustpw && net ads testjoin"

CHANNEL="python3 $(dirname "$0")/channel_check.py $DOMAIN $((10049 + O))"
export CHANNEL KRB5CCNAME=/tmp/krb5cc_0
cat > /tmp/other.ldif <<LDIF
dn: CN=OTHER,CN=Computers,DC=corp,DC=example,DC=test
objectClass: computer
sAMAccountName: OTHER\$
userAccountControl: 4128
LDIF
if [ -n "${KERBEROS_CHANNEL:-}" ]; then
    as administrator "$PASSWORD"
    ldapadd -N -Q -Y GSSAPI -H "ldap://$S" -f /tmp/other.ldif
    check "a sealed Kerberos sign-in as the machine opens a channel, a weaker one does not" bash -c "kinit -k 'CLIENT1\$' && kvno -q host/$S && \$CHANNEL 'CLIENT1\$' open"
    check "a machine cannot open a channel for another" bash -c "\$CHANNEL 'OTHER\$' refused"
    as ann New-Gum-Leaf-99; kvno -q "host/$S"
    check "a user cannot open a machine's channel" bash -c "\$CHANNEL 'CLIENT1\$' refused"
    as administrator "$PASSWORD"; kvno -q "host/$S"
    check "nor can an administrator" bash -c "\$CHANNEL 'CLIENT1\$' refused"
    finish
fi
check "the Kerberos form is refused while it is switched off" bash -c "kinit -k 'CLIENT1\$' && kvno -q host/$S && \$CHANNEL 'CLIENT1\$' refused"

as administrator "$PASSWORD"
rpc() { rpcclient "$S" --use-kerberos=required -c "$1" < /dev/null 2>&1; }
export -f rpc
cat > /tmp/probe.ldif <<LDIF
dn: CN=PROBE,CN=Computers,DC=corp,DC=example,DC=test
objectClass: computer
sAMAccountName: PROBE\$
userAccountControl: 4128
LDIF
check "a computer account is made over LDAP" ldapadd -N -Q -Y GSSAPI -H "ldap://$S" -f /tmp/probe.ldif
check "SAMR sets its password, sealed with AES" bash -c "! rpc 'setuserinfo2 PROBE\$ 31 Probe-Secret-1234' | grep NT_STATUS"
check "SAMR refuses a password sealed with RC4" bash -c "rpc 'setuserinfo2 PROBE\$ 24 Probe-Secret-1234' | grep -q NT_STATUS_NOT_SUPPORTED"
check "Netlogon refuses Zerologon and unprotected calls" bash -c "kvno cifs/$S && KRB5CCNAME=/tmp/krb5cc_0 python3 $(dirname "$0")/netlogon_check.py $DOMAIN PROBE Probe-Secret-1234"
echo "$out" | grep '^ok' | sed 's/^/      /'
finish
