---
name: destroy
description: Delete all transcribe-api AWS infrastructure with Terraform (plan, user confirms, destroy), then verify no instance is left running and remove local test files.
disable-model-invocation: true
---

This deletes the instances, their disks and the Parameter Store token. Never apply without
the user's explicit "yes" in this conversation, even though they invoked the command.

1. Make the destroy plan:

   ```
   pwsh -NoProfile -File scripts/destroy.ps1 -Plan
   ```

2. Show the user the "Plan: 0 to add, 0 to change, N to destroy" line, ask whether to
   destroy, and stop.

3. Only after the user says yes:

   ```
   pwsh -NoProfile -File scripts/destroy.ps1 -Apply
   ```

   It checks that no instance tagged `project=transcribe-api` is left. If the user says
   no, delete `terraform/destroy.tfplan`.

If destroy fails part-way, rerun both steps: Terraform only plans what is still there.
