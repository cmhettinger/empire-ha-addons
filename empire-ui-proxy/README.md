# Empire UI proxy

This Home Assistant add-on forwards a small set of read-only requests to the
temporary HTTPS Empire UI probe. It does not expose a host port, serve the UI
itself, connect to a database, or forward browser headers or cookies.

Configure the installed app with:

| Option | Value |
| --- | --- |
| owner_user_id | Exact 32-character lowercase HA user ID authorized for the trial |
| upstream_ip | Private IPv4 address of Hub-1; HTTPS port 8443 is fixed |
| upstream_cert_b64 | One-line base64 encoding of the probe's self-signed non-CA DER certificate with SAN DNS:empire-ui-probe |
| gateway_token | Private 64-character lowercase hex token shared only with the probe |

Do not commit the installed options. Start the app after onboarding both
sides, then enable **Show in sidebar**. The admin-only **Empire UI** entry
also requires the exact owner identity from the Supervisor. If the identity
header is unavailable, access is denied rather than granted by default.

Test through the usual remote HA URL. Open the page and nested link, run the
connection check, and download the dummy PDF. Stop the add-on to disable the
route immediately; uninstall the add-on when retiring the probe.

The app icon and logo use canonical Empire art from Empire Lab. Home
Assistant's sidebar supports Material Design Icons, so it uses mdi:castle.
