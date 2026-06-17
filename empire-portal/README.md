# Empire Portal

Empire Portal is a small Home Assistant app/add-on that exposes the existing
Empire Portal through Home Assistant Ingress.

The app does not host the portal. It only reverse proxies authenticated
Ingress traffic from Home Assistant to the Astro/Caddy portal already running on
hub-1:

```text
Browser -> Nabu Casa -> Home Assistant -> Empire Portal -> hub-1 Astro/Caddy Portal
```

Upstream portal:

```text
http://hub-1.local:8088/empire/
```

## Install

1. Publish this repository to GitHub.
2. In Home Assistant, go to **Settings -> Apps**.
3. Open the app store, then open **Repositories** and add the GitHub URL for this
   repository.
4. Refresh the store if needed.
5. Install **Empire Portal**.
6. Start the app and open it from the Home Assistant sidebar.

## Notes

- Home Assistant Ingress provides the external access path and authentication.
- The app does not expose a host port.
- The portal must remain reachable from the Home Assistant OS host/container as
  `http://hub-1.local:8088/empire/`.
- The upstream site should continue to support subpath deployment. Asset URLs,
  links, and redirects should work under `/empire/`.
- For Home Assistant Ingress, browser-visible asset URLs should not assume they
  are mounted at the Home Assistant domain root. Prefer relative URLs, or make
  the portal aware of the Ingress base path.
