---
name: provision
description: Create the transcribe-api AWS infrastructure with Terraform (plan, user confirms, apply). Starts billing of about $1.05/hour.
disable-model-invocation: true
---

This creates paid AWS resources. Never apply without the user's explicit "yes" in this
conversation, even though they invoked the command.

1. Make the plan:

   ```
   pwsh -NoProfile -File scripts/provision.ps1 -Plan
   ```

2. Summarize it for the user: the "Plan: X to add, Y to change, Z to destroy" line, and
   call out anything that would be changed or destroyed (a first provision only adds).
   Remind them it costs about $1.05/hour until `/destroy`. Ask whether to apply, and stop.

3. Only after the user says yes, apply exactly the saved plan:

   ```
   pwsh -NoProfile -File scripts/provision.ps1 -Apply
   ```

   It waits until both instances are Online in SSM and prints the IPs and instance IDs.
   If the user says no, delete `terraform/provision.tfplan`.

If apply fails with `VcpuLimitExceeded`, the GPU quota is not approved yet (`/preflight`
checks it). If it fails with `InsufficientInstanceCapacity`, AWS has no g5.xlarge free in
that zone: suggest changing `availability_zone` in `terraform/variables.tf`, and ask first.

Next step: `/deploy-model`.
