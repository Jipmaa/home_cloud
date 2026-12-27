# Tailscale network policy

The policy source is [`../tailscale/policy.hujson`](../tailscale/policy.hujson). Tailscale uses HuJSON, a JSON-compatible format that permits comments. Apply it in the tailnet's **Access controls** page after confirming that `group:famille` resolves to the intended family members.

## Access model

- Family members can reach the Pi only on TCP 443, where private Tailscale Serve should expose Nextcloud over HTTPS.
- There is no family-to-family network grant. The `group:famille` membership must contain the family accounts other than the owner, since the owner gets a separate all-device grant. The `tests` section checks common TCP ports and ICMP between family devices.
- Tailscale Taildrop is separate from network grants and is limited to a user's own personal devices. It does not send files to the tagged Pi. Family members upload to Nextcloud over HTTPS instead.
- The owner has network access to tailnet devices. Tailscale SSH to the Pi is restricted to the owner, requires periodic reauthentication, and permits the non-root Linux account `cloudadmin` only.
- `tag:nextcloud` and the future `tag:backup` can only be assigned by the tailnet owner. The Pi can reach the future backup laptop only on TCP 22; family users cannot access that tag.
- No default route, public internet access, or Funnel access is granted by this policy. Keep Tailscale Funnel disabled and do not forward router ports.

## Before using the policy

1. Verify that `group:famille` exists in the tailnet policy or as a synchronized group and contains only the intended family accounts, excluding the owner. A display name alone does not create a policy selector.
2. Enable **device approval** in the Tailscale admin console. Review and approve each new family device yourself. A device awaiting approval cannot send or receive tailnet traffic. If the tailnet does not use synchronized user/group provisioning, enable **user approval** too; Tailscale does not allow user approval and synchronized provisioning at the same time.
3. Keep yourself as the only Owner/Admin. Tailscale roles are managed in the admin console, not by this policy file.
4. Tag the Pi as `tag:nextcloud`. Configure Tailscale Serve for private HTTPS to `127.0.0.1:8080`; keep Funnel off. Confirm Nextcloud's trusted domain and HTTPS proxy settings.
5. Create the Pi's `cloudadmin` account before enabling the SSH rule. Give it only the host privileges needed for administration; do not enable root login.
6. When the backup laptop is ready, tag it `tag:backup` and configure its SSH/SFTP service and dedicated restricted backup account. Do not copy backup credentials or keys into this repository.
7. Save the policy in Tailscale Access controls. Tailscale runs `tests` and `sshTests` during policy validation and rejects the policy if an assertion fails. Run the tests again after every policy change.

The general policy tests require family HTTPS access to the Pi, deny Pi HTTP/SSH and family-to-family network access, and limit the future backup route. The SSH test verifies that family members cannot use Tailscale SSH to access the Pi. The SSH rule itself permits only the owner as `cloudadmin` and excludes root. Tailscale does not allow `autogroup:owner` as an `sshTests.src`; add a positive owner SSH test only when the owner's exact Tailscale login identity is known.
