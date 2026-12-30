#!/bin/bash
# A lab server with a made-up company in it, for trying the console and taking its pictures.
#   tests/console/lab.sh start DIR   |   tests/console/lab.sh stop DIR
# LAB_OFFSET moves every port up (default 20000, so LDAPS is on 30636). BULK=10000 also adds that
# many plain accounts, to see how the console copes. Loopback and high ports only.
set -eu
cd "$(dirname "$0")/../.."
bin=$PWD/build/bloodwood
home=$2
offset=${LAB_OFFSET:-20000}
export BLOODWOOD_HOME="$home"
. tests/interop/signal.sh
stop() { signal_lab "$home" && sleep 1; rm -f "$home.pid"; true; }
case "$1" in
stop) stop; exit 0 ;;
start) ;;
*) echo "use: $0 start|stop DIR" >&2; exit 2 ;;
esac

stop
# Only ever remove a folder this script made.
if [ -e "$home" ]; then
    [ -f "$home/.console-lab" ] || { echo "$home exists and is not a console lab" >&2; exit 1; }
    rm -rf "$home"
fi
admin_password='Red-Gum-Sap-2027'
user_password='Gum-Nut-Harbour-2027'
echo "$admin_password" | $bin init --domain corp.example.test --netbios CORP --host dc1 --port-offset "$offset" > /dev/null
touch "$home/.console-lab"
sed -i.bak 's/^passkeys = .*/passkeys = true/; s/^openid = .*/openid = true/' "$home/bloodwood.conf"
trap stop EXIT
$bin serve --home "$home" > "$home/server.log" 2>&1 &
echo $! > "$home.pid"
for _ in $(seq 1 60); do [ -S "$home/ldapi" ] && break; kill -0 $! 2>/dev/null || break; sleep 0.2; done
[ -S "$home/ldapi" ] || { echo "The server did not start:" >&2; tail -3 "$home/server.log" >&2; exit 1; }

base=DC=corp,DC=example,DC=test
$bin feature enable recycle-bin > /dev/null

for ou in People Groups Workstations Servers "Service accounts"; do $bin ou add "$ou" > /dev/null; done
for ou in Finance Operations Engineering Sales "People team" Leavers; do $bin ou add "$ou" --in "OU=People,$base" > /dev/null; done

phone=100
# person FIRST LAST TEAM TITLE OFFICE [MANAGER]
person() {
    local first=$1 last=$2 team=$3 title=$4 office=$5 manager=${6:-}
    local name="$first $last" account
    account=$(printf '%s.%s' "$first" "$last" | tr 'A-Z' 'a-z' | tr -cd 'a-z.-' | cut -c1-20)
    phone=$((phone + 1))
    echo "$user_password" | $bin user add "$account" --name "$name" --ou "OU=$team,OU=People,$base" \
        --upn "$account@corp.example.test" --mail "$account@corp.example.test" > /dev/null
    $bin user set "$account" "givenName=$first" "sn=$last" "title=$title" "department=$team" \
        "company=Wattlebird Freight" "physicalDeliveryOfficeName=$office" "l=$office" "co=Australia" \
        "telephoneNumber=02 5550 0$phone" > /dev/null
    [ -z "$manager" ] || $bin user set "$account" "manager=CN=$manager,OU=People team,OU=People,$base" > /dev/null 2>&1 || true
}

person Morgan Reid "People team" "Head of People and IT" Sydney
person Asha Menon "People team" "IT support lead" Sydney
person Tom Okafor "People team" "Service desk analyst" Melbourne

person Priya Nair Engineering "Engineering manager" Sydney
person Daniel Kim Engineering "Senior developer" Sydney
person Elena Rossi Engineering "Developer" Melbourne
person Sam Whitford Engineering "Developer" Sydney
person Mei Tanaka Engineering "Platform engineer" Melbourne
person Jonas Weber Engineering "Platform engineer" Sydney
person Ruby Sinclair Engineering "Quality analyst" Brisbane

person Grace Liu Finance "Finance manager" Sydney
person Omar Haddad Finance "Accountant" Sydney
person Chloe Martin Finance "Payroll officer" Sydney
person Noah Petrov Finance "Accounts assistant" Melbourne

person Liam Walker Operations "Operations manager" Melbourne
person Zara Ahmed Operations "Fleet coordinator" Melbourne
person Ethan Brooks Operations "Warehouse supervisor" Brisbane
person Isla Campbell Operations "Dispatcher" Brisbane
person Mateo Alvarez Operations "Dispatcher" Melbourne
person Hana Suzuki Operations "Customs broker" Sydney
person Oscar Lind Operations "Driver trainer" Brisbane

person Amara Diallo Sales "Sales manager" Sydney
person Lucas Ferreira Sales "Account executive" Brisbane
person Freya Jensen Sales "Account executive" Melbourne
person Arjun Sharma Sales "Sales coordinator" Sydney

person Nina Kowalski Leavers "Contractor" Sydney
person Peter Ong Leavers "Developer" Sydney

set_manager() { $bin user set "$1" "manager=CN=$2,OU=$3,OU=People,$base" > /dev/null; }
for who in daniel.kim elena.rossi sam.whitford mei.tanaka jonas.weber ruby.sinclair; do set_manager $who "Priya Nair" Engineering; done
for who in omar.haddad chloe.martin noah.petrov; do set_manager $who "Grace Liu" Finance; done
for who in zara.ahmed ethan.brooks isla.campbell mateo.alvarez hana.suzuki oscar.lind; do set_manager $who "Liam Walker" Operations; done
for who in lucas.ferreira freya.jensen arjun.sharma; do set_manager $who "Amara Diallo" Sales; done
for who in asha.menon tom.okafor priya.nair grace.liu liam.walker amara.diallo; do set_manager $who "Morgan Reid" "People team"; done
$bin user set priya.nair "description=Owns the delivery tracking platform" > /dev/null

$bin user disable nina.kowalski > /dev/null
$bin user disable peter.ong > /dev/null
$bin user set nina.kowalski "description=Contract ended 30 November" > /dev/null

# group NAME SCOPE DESCRIPTION MEMBERS...
group() {
    local name=$1 scope=$2 about=$3
    shift 3
    $bin group add "$name" --scope "$scope" > /dev/null
    $bin set "CN=$name,CN=Users,$base" "description=$about" > /dev/null
    local m
    for m in "$@"; do $bin group add-member "$name" "$m" > /dev/null; done
}

group "Developers" global "Writes the software" daniel.kim elena.rossi sam.whitford
group "Platform team" global "Runs the servers" mei.tanaka jonas.weber
group "Engineering" global "Everyone in Engineering" "Developers" "Platform team" priya.nair ruby.sinclair
group "Finance" global "Everyone in Finance" grace.liu omar.haddad chloe.martin noah.petrov
group "Operations" global "Everyone in Operations" liam.walker zara.ahmed ethan.brooks isla.campbell mateo.alvarez hana.suzuki oscar.lind
group "Sales" global "Everyone in Sales" amara.diallo lucas.ferreira freya.jensen arjun.sharma
group "People team" global "People and IT" morgan.reid asha.menon tom.okafor
group "All staff" universal "Everyone at Wattlebird Freight" "Engineering" "Finance" "Operations" "Sales" "People team"
group "VPN access" universal "May connect from outside the office" "Engineering" "Sales" liam.walker
group "Payroll approvers" local "May approve the pay run" grace.liu chloe.martin
group "Finance share editors" local "Change files on the finance share" "Finance"
group "Service desk" global "Resets passwords and unlocks accounts" asha.menon tom.okafor
$bin group add-member "Domain Admins" morgan.reid > /dev/null

# Stricter passwords for some. The domain's own count for everybody else.
$bin pso add "Administrators" --precedence 10 --min-length 20 --max-age none --lockout-threshold 5 > /dev/null
$bin pso apply "Administrators" "People team" > /dev/null
$bin pso add "Finance" --precedence 20 --min-length 16 --max-age 180 > /dev/null
$bin pso apply "Finance" "Finance" > /dev/null
$bin pso add "Service desk" --precedence 30 --min-length 16 --max-age 90 > /dev/null
$bin pso apply "Service desk" "Service desk" > /dev/null

# A few policies, linked where a company of this size might have them. The server makes their files.
gpo() { $bin gpo add "$1" | sed 's/^Created //'; }
baseline=$(gpo "Security baseline"); printers=$(gpo "Office printers"); laptops=$(gpo "Laptop power settings"); $bin gpo add "Kiosk mode" > /dev/null
$bin gpo link "$baseline" "$base" --enforced > /dev/null
$bin gpo link "$printers" "OU=People,$base" > /dev/null
$bin gpo link "$laptops" "OU=People,$base" > /dev/null
drivers=$(gpo "Driver tablets")
$bin gpo link "$drivers" "OU=Operations,OU=People,$base" > /dev/null

# Groups and the rest go to their own folders.
ldapi="ldapi://$(python3 -I -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.argv[1],safe=""))' "$home/ldapi")"
OL=${OPENLDAP_BIN:-/opt/homebrew/opt/openldap/bin}; [ -d "$OL" ] || OL=/usr/bin
move() { "$OL/ldapmodrdn" -Q -Y EXTERNAL -H "$ldapi" -r -s "$2" "$1" "${1%%,*}" > /dev/null; }
for g in "Developers" "Platform team" "Engineering" "Finance" "Operations" "Sales" "People team" "All staff" "VPN access" \
    "Payroll approvers" "Finance share editors" "Service desk"; do
    move "CN=$g,CN=Users,$base" "OU=Groups,$base"
done

for pc in SYD-LT-014 SYD-LT-022 SYD-LT-031 MEL-LT-007 MEL-LT-009 BNE-WS-002; do
    $bin computer add "$pc" > /dev/null
    move "CN=$pc,CN=Computers,$base" "OU=Workstations,$base"
done
for pc in SYD-FILE-01 SYD-APP-01; do
    $bin computer add "$pc" > /dev/null
    move "CN=$pc,CN=Computers,$base" "OU=Servers,$base"
done
echo "$user_password" | $bin user add svc-backup --name "Backup service" --ou "OU=Service accounts,$base" > /dev/null
$bin user set svc-backup "description=Nightly backups of the file server" > /dev/null

# Something in the recycle bin.
echo "$user_password" | $bin user add casey.morris --name "Casey Morris" --ou "OU=Operations,OU=People,$base" > /dev/null
$bin group add-member "Operations" casey.morris > /dev/null
$bin user delete casey.morris > /dev/null
echo "$user_password" | $bin user add jordan.blake --name "Jordan Blake" --ou "OU=Sales,OU=People,$base" > /dev/null
$bin user delete jordan.blake > /dev/null
$bin group add "Christmas party 2026" > /dev/null
$bin group delete "Christmas party 2026" > /dev/null

# One account is locked out, the way it happens: ten wrong passwords.
krb=${KRB5_BIN:-/opt/homebrew/opt/krb5/bin}
work=$(mktemp -d)
cat > "$work/krb5.conf" <<CONF
[libdefaults]
  default_realm = CORP.EXAMPLE.TEST
  dns_lookup_kdc = false
  dns_canonicalize_hostname = false
  rdns = false
[realms]
  CORP.EXAMPLE.TEST = {
    kdc = 127.0.0.1:$((10088 + offset))
  }
CONF
for _ in $(seq 1 11); do
    echo 'not-the-password' | KRB5_CONFIG="$work/krb5.conf" KRB5CCNAME="FILE:$work/cc" "$krb/kinit" ethan.brooks > /dev/null 2>&1 || true
done
rm -rf "$work"
$bin user show ethan.brooks | grep -q 'locked  *yes' || { echo "The lab account that should be locked out is not" >&2; exit 1; }

if [ -n "${BULK:-}" ]; then
    $bin ou add "Bulk" > /dev/null
    awk -v n="$BULK" -v base="$base" 'BEGIN {
        for (i = 1; i <= n; i++) {
            printf "dn: CN=Depot Account %05d,OU=Bulk,%s\nobjectClass: user\nsAMAccountName: depot%05d\nmail: depot%05d@corp.example.test\ndescription: Scanner login %d\nuserAccountControl: 514\n\n", i, base, i, i, i, (i * 7919) % 100000
        }
    }' | "$OL/ldapadd" -Q -Y EXTERNAL -H "$ldapi" > /dev/null
fi

trap - EXIT
echo "Lab ready. Sign in as morgan.reid@corp.example.test with $user_password:"
echo "  build/bloodwood-console --host dc1.corp.example.test --port $((10636 + offset)) --address 127.0.0.1 --ca $home/tls/ca.pem --user morgan.reid@corp.example.test"
