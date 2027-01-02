# Empire UI proxy

This add-on provides the **Empire UI** sidebar entry through Home
Assistant Ingress. It has no host port, UI runtime, or database connection.
Only the Supervisor can reach the configured upstream, and the signed-in
Home Assistant user must match the configured owner or an explicitly
allowed Weather-only ID. Non-admin users can see the sidebar, but unknown
IDs receive 403. FastAPI enforces workspace permissions independently.

Configure these options in Home Assistant. Do not commit installed options or
include credential values in logs or support output.

| Option | Value |
| --- | --- |
| owner_user_id | Exact 32-character lowercase Home Assistant user ID allowed to use the panel |
| weather_user_ids | List of exact non-owner HA IDs approved for Weather only; defaults to empty. Match the private Hub-1 Weather user mapping. |
| upstream_ip | Private IPv4 address of Hub-1 |
| upstream_mode | probe (default), or app after the real Empire UI passes staging checks |
| upstream_cert_b64 | Probe: single-line base64 DER of the self-signed non-CA certificate for DNS:empire-ui-probe, fixed HTTPS port 8443 |
| gateway_token | Probe: private 64-character lowercase hex token (keep for rollback) |
| app_upstream_cert_b64 | App: single-line base64 DER of the self-signed non-CA certificate for DNS:empire-ui, fixed HTTPS port 8444 |
| app_gateway_token | App: separate private 64-character lowercase hex token |

The probe continues to receive only its own dedicated gateway credential.
App mode reconstructs the Empire identity and app key after checking the
Supervisor's socket peer and actual allowed identity; it does not forward browser
identity, HA cookies, authorization, or forwarding headers. Relative assets
and API URLs stay under the current Ingress prefix. Read-only routes are
explicitly allowlisted. Audio streams support a single byte range and an
optional explicit download; PDF delivery is a read-only attachment. Radar serves only images from the published briefing.

Use app mode; the temporary probe has been retired. Keep installed private
settings intact when updating the add-on. Use Home Assistant **Open Web UI** or enable **Show in
sidebar**, then verify session, navigation, and Weather PDF/audio (when
published). Use the normal remote HA URL for the end-to-end check. To roll
back, restore the prior verified app and matching gateway revision/settings.
Remove a user from both private allowlists to revoke access.
Stop this add-on to disable this remote route immediately.

The app icon and logo use canonical Empire art from Empire Lab. Home
Assistant's sidebar supports Material Design Icons, so it uses mdi:castle.

## Projects
Version 0.4 permits only the fixed human Projects API paths, solely for the
verified HA owner. JSON bodies and the distinct same-origin write header
are forwarded only for those paths. Weather-only users, untrusted peers,
and private agent routes remain denied. No new ports, secrets, or HA
permissions are required. The isolated Projects proxy regression uses the
actual Hub edge and scoped PostgreSQL writer.

Version 0.4.1 adds the exact read-only Ideas report route for EMPIRE-38.
The report remains owner-only; no report writes or private agent routes are
forwarded. Existing Projects and Weather access stays unchanged.

Version 0.4.2 adds Pinned task listing and the two exact owner-only PUT
routes for pin state and default landing preference (EMPIRE-54). The
private agent API remains inaccessible through Ingress.

Version 0.4.3 adds the owner-only disposable personal Chores routes.
Version 0.4.4 adds the exact personal Chores label list/create and label
edit/delete routes. Existing Chores text edits can optionally include
the label assignment; all writes retain the trusted write header.
No private agent routes or broader project access are introduced.
