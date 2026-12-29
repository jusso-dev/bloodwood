#!/bin/bash
# Two sites on Apache that sign people in through the lab's server, and two browsers that visit them. Runs
# inside the browser container.
. "$(dirname "$0")/linux-browsers.sh"
echo "127.0.0.1 wiki.example.test vault.example.test" >> /etc/hosts
# Apache asks the server itself, and checks its certificate like the browsers do.
cp $ca /usr/local/share/ca-certificates/lab.crt && update-ca-certificates > /dev/null 2>&1
{
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout /tmp/apps-ca.key -out /etc/apps-ca.pem -days 5 -subj "/CN=Test applications" -addext "keyUsage=critical,keyCertSign"
    openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout /etc/ssl/private/apps.key -out /tmp/apps.csr -subj "/CN=wiki.example.test"
    printf 'subjectAltName=DNS:wiki.example.test,DNS:vault.example.test\nextendedKeyUsage=serverAuth\n' > /tmp/apps.ext
    openssl x509 -req -in /tmp/apps.csr -CA /etc/apps-ca.pem -CAkey /tmp/apps-ca.key -days 5 -extfile /tmp/apps.ext -out /etc/ssl/certs/apps.pem
    chmod 644 /etc/apps-ca.pem
} > /tmp/made.log 2>&1 || { cat /tmp/made.log; exit 1; }
trust apps /etc/apps-ca.pem
a2enmod -q ssl cgid auth_openidc > /dev/null
a2dissite -q 000-default > /dev/null
echo "Listen 9443" > /etc/apache2/ports.conf; echo "Listen 9444" >> /etc/apache2/ports.conf
mkdir -p /srv/app
cat > /srv/app/who <<'CGI'
#!/bin/sh
printf 'Content-Type: text/plain\r\n\r\n'
echo "site=$SERVER_NAME user=$REMOTE_USER"
env | grep '^OIDC_CLAIM_' | sort
CGI
cat > /srv/app/sorry <<'CGI'
#!/bin/sh
printf 'Content-Type: text/plain\r\n\r\n'
echo "turned away: $REDIRECT_OIDC_ERROR: $REDIRECT_OIDC_ERROR_DESC"
CGI
chmod 755 /srv/app/who /srv/app/sorry
site() { # name, port, how it sends its secret
    cat <<CONF
<VirtualHost 127.0.0.1:$2>
  ServerName $1.example.test
  SSLEngine on
  SSLCertificateFile /etc/ssl/certs/apps.pem
  SSLCertificateKeyFile /etc/ssl/private/apps.key
  OIDCProviderMetadataURL https://$NAME:$PORT/.well-known/openid-configuration
  OIDCClientID $1
  OIDCClientSecret $(cat "/t/work/$O/$1.secret")
  OIDCRedirectURI https://$1.example.test:$2/cb
  OIDCCryptoPassphrase only-for-this-test-$1
  OIDCScope "openid profile email groups"
  OIDCPKCEMethod S256
  OIDCProviderTokenEndpointAuth $3
  OIDCIDTokenSignedResponseAlg ES256
  OIDCRemoteUserClaim preferred_username
  OIDCPassClaimsAs environment
  ScriptAlias /who /srv/app/who
  ScriptAlias /sorry /srv/app/sorry
  ErrorDocument 500 /sorry
  ErrorDocument 400 /sorry
  <Location />
    AuthType openid-connect
    Require valid-user
  </Location>
  <Location /sorry>
    AuthType None
    Require all granted
  </Location>
</VirtualHost>
CONF
}
{ site wiki 9443 client_secret_basic; site vault 9444 client_secret_post; } > /etc/apache2/sites-enabled/apps.conf
apache2ctl configtest > /tmp/config.log 2>&1 || { cat /tmp/config.log; exit 1; }
apache2ctl start > /dev/null 2>&1
start_drivers
use() { # browser, driver's port, user, password, whether they are in the group
    su visitor -c "python3 /t/openid_check.py $1 http://127.0.0.1:$2 https://$NAME:$PORT $3 $4 $5" > "/tmp/$1.out" 2>&1
}
use Chromium 9515 ann New-Gum-Leaf-99 yes & one=$!
use Firefox 4444 bob Blue-Gum-Leaf-88 no & two=$!
bad=0
wait $one || bad=1
wait $two || bad=1
cat /tmp/Chromium.out /tmp/Firefox.out
[ $bad = 0 ] || tail -12 /var/log/apache2/error.log
exit $bad
