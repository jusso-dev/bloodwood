#!/bin/bash
# Runs inside the client container. Remote procedure calls over TCP: the endpoint mapper, Kerberos
# sign-in with signing and sealing, and what is refused.
. "$(dirname "$0")/linux-common.sh"
S=dc1.$DOMAIN
K=--use-kerberos=required
tcp() { timeout 20 rpcclient "ncacn_ip_tcp:$S[$1]" $K -c "$2" < /dev/null 2>&1; }
export -f tcp
export S K DOMAIN
as administrator "$PASSWORD"
kvno -q "host/$S" "cifs/$S" "ldap/$S" > /dev/null
check "Impacket lists the endpoints" bash -c "KRB5CCNAME=/tmp/krb5cc_0 python3 $(dirname "$0")/tcp_check.py $DOMAIN $((10049 + O)) endpoints"
for how in seal sign; do
    check "SAMR over TCP with $how" bash -c "tcp $how enumdomusers | grep -q 'user:.ann.'"
    check "LSA over TCP with $how" bash -c "tcp $how 'lookupnames ann' | grep -q 'S-1-5-21-.*User: 1'"
    check "with SPNEGO around Kerberos, and $how" bash -c "tcp spnego,$how enumdomusers | grep -q 'user:.ann.'"
done
# Newer rpcclient sets passwords only where SMB gives it a session key, so this goes over the pipe.
check "a password set on a sealed pipe, with AES, works" bash -c "timeout 20 rpcclient 'ncacn_np:$S[seal]' $K -c 'setuserinfo2 bob 31 Fresh-Gum-Leaf-77' < /dev/null 2>&1 | tee /tmp/o; ! grep NT_STATUS /tmp/o && echo Fresh-Gum-Leaf-77 | kinit -c /tmp/bob bob"
check "sealing on a named pipe works too" bash -c "timeout 20 rpcclient 'ncacn_np:$S[seal]' $K -c enumdomusers < /dev/null 2>&1 | grep -q 'user:.ann.'"
check "the directory interface describes the domain controllers" bash -c "KRB5CCNAME=/tmp/krb5cc_0 python3 $(dirname "$0")/controllers_check.py $DOMAIN $((10049 + O)) administrator"
check "a long answer comes in pieces and is put together" bash -c "for i in \$(seq 1 25); do echo createdomuser longer-account-name-\$i; done > /tmp/many; tcp seal \"\$(paste -sd';' /tmp/many)\" > /dev/null; for i in 1 2 3; do tcp seal enumdomusers; tcp seal querydispinfo; done > /tmp/o; [ \$(grep -c 'longer-account-name' /tmp/o) = 150 ]"
check "calls without sign-in are refused, changed ones too" bash -c "KRB5CCNAME=/tmp/krb5cc_0 python3 $(dirname "$0")/tcp_check.py $DOMAIN $((10049 + O)) refusals"
as ann New-Gum-Leaf-99
check "an ordinary user cannot create accounts over TCP" bash -c "tcp seal 'createdomuser sneaky' | grep -q ACCESS_DENIED"
finish
