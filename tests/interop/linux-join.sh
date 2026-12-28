#!/bin/bash
# Runs inside the client container. Joins the lab domain with adcli and signs a user in through SSSD.
. "$(dirname "$0")/linux-common.sh"

check "DNS finds the domain controller" bash -c "dig +short _ldap._tcp.dc._msdcs.$DOMAIN SRV | grep -q dc1"
check "kinit finds the KDC through DNS" bash -c "echo '$PASSWORD' | kinit administrator"
check "adcli discovers the domain" bash -c "adcli info $DOMAIN | tee /tmp/info | grep -q 'domain-controller = dc1.$DOMAIN'"
cat /tmp/info 2>/dev/null | sed 's/^/      /'
check "the locator reply names the domain and site" grep -q 'domain-short = CORP' /tmp/info
check "adcli joins the domain" bash -c "echo '$PASSWORD' | adcli join --domain $DOMAIN --domain-controller dc1.$DOMAIN -U Administrator --stdin-password --host-fqdn client1.$DOMAIN -v"
# The container's port forwarders lose a packet now and then on a busy machine, so this retries.
check "the machine account can sign in with its keytab" bash -c "for _ in 1 2 3; do kinit -k 'CLIENT1$' -c /tmp/machine && exit 0; sleep 0.5; done; exit 1"
check "adcli tests the join" adcli testjoin -D $DOMAIN
check "adcli creates a user" bash -c "echo '$PASSWORD' | adcli create-user --domain $DOMAIN --domain-controller dc1.$DOMAIN -U Administrator --stdin-password lena --display-name 'Lena Hart'"

mkdir -p /etc/sssd
cat > /etc/sssd/sssd.conf <<CONF
[sssd]
domains = $DOMAIN
services = nss, pam
[domain/$DOMAIN]
id_provider = ad
access_provider = ad
ad_domain = $DOMAIN
krb5_realm = $REALM
cache_credentials = false
ldap_id_mapping = true
use_fully_qualified_names = false
ad_gpo_access_control = disabled
debug_level = 6
CONF
chmod 600 /etc/sssd/sssd.conf
sed -i 's/^passwd:.*/passwd: files sss/; s/^group:.*/group: files sss/' /etc/nsswitch.conf
sssd -D 2>/tmp/sssd.err || cat /tmp/sssd.err
for _ in 1 2 3 4 5 6 7 8 9 10; do getent passwd ann >/dev/null && break; sleep 1; done
check "SSSD resolves a domain user" getent passwd ann
check "SSSD resolves group membership" bash -c "id ann | tee /tmp/id | grep -qi 'staff'"
cat /tmp/id 2>/dev/null | sed 's/^/      /'
check "SSSD signs a user in through PAM" bash -c "echo 'New-Gum-Leaf-99' | sssctl user-checks ann -a auth -s system-auth 2>&1 | tee /tmp/pam | grep -q 'pam_authenticate for user \[ann\]: Success'"
check "SSSD refuses a wrong password" bash -c "! echo 'wrong' | sssctl user-checks ann -a auth -s system-auth 2>&1 | grep -q 'pam_authenticate for user \[ann\]: Success'"
check "nsupdate without a key is refused" bash -c "! printf 'server dc1.$DOMAIN\nzone $DOMAIN\nupdate add rogue.$DOMAIN 600 A 10.6.6.6\nsend\n' | nsupdate"
check "nsupdate signs a DNS update with the machine account" bash -c "kinit -k 'CLIENT1\$' && printf 'server dc1.$DOMAIN\nzone $DOMAIN\nupdate add client1.$DOMAIN 600 A 10.9.8.7\nsend\n' | nsupdate -g && dig +short client1.$DOMAIN | grep -q 10.9.8.7"
check "Samba reads the domain with net ads" bash -c "echo '$PASSWORD' | kinit administrator; net ads info -S dc1.$DOMAIN --option=realm=$REALM --option=workgroup=CORP | grep -q 'LDAP server name: dc1'"
finish
