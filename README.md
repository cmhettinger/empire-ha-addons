# Empire Home Assistant Apps

Custom Home Assistant apps/add-ons used by the Empire ecosystem.

## Apps

- **Empire Portal**: exposes the existing Astro/Caddy portal running on hub-1
  through Home Assistant Ingress.

## Install In Home Assistant

1. Publish this directory as a GitHub repository named `empire-ha-addons`.
2. In Home Assistant, open **Settings -> Apps**.
3. Open the app store, then open **Repositories** and add the GitHub
   repository URL.
4. Refresh the store if needed.
5. Install and start **Empire Portal**.

Home Assistant discovers apps/add-ons by reading `repository.yaml` at the
repository root, then scanning each app folder for its own `config.yaml`.
