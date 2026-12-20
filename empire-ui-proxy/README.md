# Empire UI proxy

This add-on provides the admin-only **Empire UI** sidebar entry through Home
Assistant Ingress. It has no host port, UI runtime, or database connection.
Only the Supervisor can reach the configured upstream, and the signed-in
Home Assistant user must match the exact configured owner.

Configure these options in Home Assistant. Do not commit installed options or
include credential values in logs or support output.

| Option | Value |
| --- | --- |
| owner_user_id | Exact 32-character lowercase Home Assistant user ID allowed to use the panel |
| upstream_ip | Private IPv4 address of Hub-1 |
| upstream_mode | probe (default), or app after the real Empire UI passes staging checks |
| upstream_cert_b64 | Probe: single-line base64 DER of the self-signed non-CA certificate for DNS:empire-ui-probe, fixed HTTPS port 8443 |
| gateway_token | Probe: private 64-character lowercase hex token (keep for rollback) |
| app_upstream_cert_b64 | App: single-line base64 DER of the self-signed non-CA certificate for DNS:empire-ui, fixed HTTPS port 8444 |
| app_gateway_token | App: separate private 64-character lowercase hex token |

The probe continues to receive only its own dedicated gateway credential.
App mode reconstructs the Empire identity and app key after checking the
Supervisor's socket peer and owner identity; it does not forward browser
identity, HA cookies, authorization, or forwarding headers. Relative assets
and API URLs stay under the current Ingress prefix. Read-only routes are
explicitly allowlisted. Audio streams support a single byte range and an
optional explicit download; PDF delivery is a read-only attachment. Radar serves only images from the published briefing.

Keep both sets of options. To switch, set upstream_mode to app and restart
only this add-on. Use Home Assistant **Open Web UI** or enable **Show in
sidebar**, then verify session, navigation, and Weather PDF/audio (when
published). Use the normal remote HA URL for the end-to-end check. To roll
back, set upstream_mode to probe and restart only this add-on; the previous
port, credentials, and route contract are restored without reinstalling it.
Stop this add-on to disable this remote route immediately.

The app icon and logo use canonical Empire art from Empire Lab. Home
Assistant's sidebar supports Material Design Icons, so it uses mdi:castle.
