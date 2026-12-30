#!/bin/bash
# Two sites on Apache that sign people in through the lab's server, and two browsers that visit them. Runs
# inside the browser container.
. "$(dirname "$0")/linux-browsers.sh"
echo "127.0.0.1 wiki.example.test vault.example.test" >> /etc/hosts
# Apache asks the server itself, and checks its certificate like the browsers do.
cp $ca /usr/local/share/ca-certificates/lab.crt && update-ca-certificates > /dev/null 2>&1
cp "/t/work/$O/apps-ca.pem" /etc/apps-ca.pem && cp "/t/work/$O/apps.pem" /etc/ssl/certs/apps.pem && cp "/t/work/$O/apps.key" /etc/ssl/private/apps.key || exit 1
chmod 644 /etc/apps-ca.pem
trust apps /etc/apps-ca.pem
a2enmod -q ssl cgid auth_openidc > /dev/null
a2dissite -q 000-default > /dev/null
echo "Listen 9443" > /etc/apache2/ports.conf; echo "Listen 9444" >> /etc/apache2/ports.conf
mkdir -p /srv/app /talk; chmod 777 /talk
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
cat > /srv/app/bye <<'CGI'
#!/bin/sh
printf 'Content-Type: text/plain\r\n\r\n'
echo "signed out of the wiki"
CGI
chmod 755 /srv/app/who /srv/app/sorry /srv/app/bye
site() { # name, port, how it sends its secret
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
  OIDCScope "openid profile email groups"
  OIDCPKCEMethod S256
  OIDCProviderTokenEndpointAuth $3
  OIDCIDTokenSignedResponseAlg ES256
  OIDCRemoteUserClaim preferred_username
  OIDCPassClaimsAs environment
  ScriptAlias /who /srv/app/who
  ScriptAlias /sorry /srv/app/sorry
  ScriptAlias /bye /srv/app/bye
  ErrorDocument 500 /sorry
  ErrorDocument 400 /sorry
  <Location />
    AuthType openid-connect
    Require valid-user
  </Location>
  <LocationMatch "^/(sorry|bye)$">
    AuthType None
    Require all granted
  </LocationMatch>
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
