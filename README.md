# Empire Home Assistant Add-ons

Custom Home Assistant add-ons used by the Empire ecosystem.

## Add-ons

- **Empire Portal**: exposes the existing Astro/Caddy portal running on hub-1
  through Home Assistant Ingress.

## Install In Home Assistant

1. Publish this directory as a GitHub repository named `empire-ha-addons`.
2. In Home Assistant, open **Settings -> Add-ons -> Add-on Store**.
3. Open the three-dot menu, choose **Repositories**, and add the GitHub
   repository URL.
4. Refresh the store if needed.
5. Install and start **Empire Portal**.

Home Assistant discovers add-ons by reading `repository.yaml` at the repository
root, then scanning each add-on folder for its own `config.yaml`.
