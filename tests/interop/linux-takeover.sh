#!/bin/bash
# Two sites on Apache that know one address, and a browser. Runs inside the browser container.
. "$(dirname "$0")/linux-browsers.sh"
# The address leads to the first server, until the file "second" is there.
kill %1; wait %1 2> /dev/null
echo "127.0.0.1 id.corp.example.test wiki.example.test vault.example.test" >> /etc/hosts
NAME=id.corp.example.test
mkdir -p /srv/app /talk; chmod 777 /talk
leads() { exec socat "TCP4-LISTEN:$PORT,bind=127.0.0.1,fork,reuseaddr" "TCP4:$HOST:$1"; }
( leads "$PORT" & s=$!
  until [ -e /talk/second ]; do sleep 0.2; done
  kill $s; wait $s 2> /dev/null
  sleep 0.5; leads $((10443 + SECOND)) ) &
cat $ca "/t/work/$O/ca2.pem" > /tmp/both.pem
install -m 644 "/t/work/$O/ca2.pem" /etc/lab-ca2.pem; install -m 644 "/t/work/$O/apps-ca.pem" /etc/apps-ca.pem
trust second /etc/lab-ca2.pem; trust apps /etc/apps-ca.pem
cp $ca /usr/local/share/ca-certificates/lab.crt; cp /etc/lab-ca2.pem /usr/local/share/ca-certificates/lab2.crt; update-ca-certificates > /dev/null 2>&1
cp "/t/work/$O/apps.pem" /etc/ssl/certs/apps.pem; cp "/t/work/$O/apps.key" /etc/ssl/private/apps.key
a2enmod -q ssl cgid auth_openidc > /dev/null; a2dissite -q 000-default > /dev/null
printf 'Listen 9443\nListen 9444\n' > /etc/apache2/ports.conf
printf '#!/bin/sh\nprintf "Content-Type: text/plain\\r\\n\\r\\n"\necho "site=$SERVER_NAME user=$REMOTE_USER iss=$OIDC_CLAIM_iss"\n' > /srv/app/who; chmod 755 /srv/app/who
site() { # name, port
    cat <<CONF
<VirtualHost *:$2>
  ServerName $1.example.test
  SSLEngine on
  SSLCertificateFile /etc/ssl/certs/apps.pem
  SSLCertificateKeyFile /etc/ssl/private/apps.key
  OIDCProviderMetadataURL https://$NAME:$PORT/.well-known/openid-configuration
  OIDCClientID $1
  OIDCClientSecret $(cat "/t/work/$O/$1.secret")
  OIDCRedirectURI https://$1.example.test:$2/cb
  OIDCCryptoPassphrase only-for-this-test-$1
  OIDCPKCEMethod S256
  OIDCIDTokenSignedResponseAlg ES256
  OIDCRemoteUserClaim preferred_username
  OIDCScope "openid profile"
  OIDCPassClaimsAs environment
  ScriptAlias /who /srv/app/who
  <Location />
    AuthType openid-connect
    Require valid-user
  </Location>
</VirtualHost>
CONF
}
{ site wiki 9443; site vault 9444; } > /etc/apache2/sites-enabled/apps.conf
apache2ctl configtest > /tmp/config.log 2>&1 || { cat /tmp/config.log; exit 1; }
apache2ctl start > /dev/null 2>&1
start_drivers
su visitor -c "python3 /t/takeover_check.py Chromium http://127.0.0.1:9515 https://$NAME:$PORT ann New-Gum-Leaf-99"; bad=$?
[ $bad = 0 ] || tail -12 /var/log/apache2/error.log
exit $bad
