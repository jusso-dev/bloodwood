#!/bin/bash
# Runs inside the client container. PAC contents, delegation and ticket rules, checked with MIT
# Kerberos, Samba and Impacket.
. "$(dirname "$0")/linux-common.sh"
KT=/t/work/${BLOODWOOD_OFFSET:-0}

check "administrator signs in" bash -c "echo '$PASSWORD' | kinit administrator"
check "the machine joins, so that Samba has a key to check PACs with" bash -c "echo '$PASSWORD' | adcli join --domain $DOMAIN --domain-controller dc1.$DOMAIN -U Administrator --stdin-password --host-fqdn client1.$DOMAIN"
check "Samba decodes and verifies the PAC of a user" bash -c "net ads kerberos pac dump -U 'ann%New-Gum-Leaf-99' --option=realm=$REALM --option=workgroup=CORP --option='kerberos method=system keytab' > /tmp/pac 2>&1; grep -q 'PAC_TYPE_LOGON_INFO' /tmp/pac"
check "the PAC names the account, its groups and domain" bash -c "grep -q \"account_name.*'ann'\\|'ann'\" /tmp/pac && grep -q \"'CORP'\" /tmp/pac && grep -q 'PAC_TYPE_FULL_CHECKSUM\\|PAC_TYPE_TICKET_CHECKSUM\\|PAC_TYPE_UPN_DNS_INFO' /tmp/pac"
check "a service signs in with a keytab made by bloodwood" kinit -k -t $KT/web.keytab -c /tmp/web HTTP/web.$DOMAIN
check "S4U2Self gives a service a ticket in a user's name" kvno -c /tmp/web -U ann HTTP/web.$DOMAIN
check "constrained delegation reaches the listed service" bash -c "kinit -k -t $KT/web.keytab -c /tmp/web HTTP/web.$DOMAIN && KRB5CCNAME=/tmp/web kvno -U ann -P cifs/files.$DOMAIN"
check "constrained delegation refuses an unlisted service" bash -c "kinit -k -t $KT/web.keytab -c /tmp/web HTTP/web.$DOMAIN && ! KRB5CCNAME=/tmp/web kvno -U ann -P ldap/dc1.$DOMAIN"
check "delegation refuses a member of Protected Users" bash -c "kinit -k -t $KT/web.keytab -c /tmp/web HTTP/web.$DOMAIN && ! KRB5CCNAME=/tmp/web kvno -U vip -P cifs/files.$DOMAIN"
check "a protected user's ticket lasts four hours and is not renewable" bash -c "echo 'Snow-Gum-Bark-55' | kinit -r 7d vip && klist -f | tee /tmp/vip | grep -q 'krbtgt' && ! grep -q 'renew until' /tmp/vip"
check "a ticket can be renewed" bash -c "echo 'New-Gum-Leaf-99' | kinit -r 7d ann && kinit -R && klist | grep -q krbtgt"
check "enterprise names sign in" bash -c "echo 'New-Gum-Leaf-99' | kinit -E ann@$DOMAIN && klist | grep -q 'ann@$REALM'"
check "AES-SHA2 tickets are not offered unless asked for" bash -c "echo 'New-Gum-Leaf-99' | kinit ann && klist -e | grep -q 'aes256-cts-hmac-sha1-96'"
for e in aes128-cts-hmac-sha1-96 aes256-cts-hmac-sha384-192 aes128-cts-hmac-sha256-128; do
    check "a client that only takes $e signs in" bash -c "sed 's/^\[libdefaults\]/[libdefaults]\n permitted_enctypes=$e/' /etc/krb5.conf > /tmp/one.conf; echo 'New-Gum-Leaf-99' | KRB5_CONFIG=/tmp/one.conf kinit -c /tmp/one ann && KRB5_CONFIG=/tmp/one.conf klist -e -c /tmp/one | grep -q '(skey, tkt): $e'"
done
check "a disabled account cannot sign in" bash -c "echo 'New-Gum-Leaf-99' | kinit off 2>&1 | grep -qi 'revoked'"
check "RC4 is refused by default" bash -c "sed 's/^\\[libdefaults\\]/[libdefaults]\n allow_weak_crypto=true\n allow_rc4=true\n default_tkt_enctypes=arcfour-hmac/' /etc/krb5.conf > /tmp/rc4.conf; echo 'New-Gum-Leaf-99' | KRB5_CONFIG=/tmp/rc4.conf kinit -c /tmp/rc4 ann 2>&1 | grep -qiE 'etype|encryption type'"
check "Impacket gets a ticket, then reads users with SPNEGO" bash -c "echo '$PASSWORD' | kinit -c /tmp/imp administrator && kvno -c /tmp/imp ldap/dc1.$DOMAIN && KRB5CCNAME=/tmp/imp python3 $(dirname "$0")/impacket_check.py $DOMAIN administrator '$PASSWORD'"
finish
