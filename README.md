# IaCM | Tidbits | Ansible Playbook — Configure a Linux Pod over SSH

> **Bite-sized how-to** | ~25 min setup

---

## What is Harness IaCM configuration management?

Harness **Infrastructure as Code Management (IaCM)** combines infrastructure provisioning with ongoing configuration. Terraform or OpenTofu can create the compute resources, while Ansible configures what runs inside them: packages, services, files, users, and security settings.

For Ansible, Harness connects three resources:

1. An **inventory** defines the target hosts, groups, connection settings, and variables.
2. A **playbook registration** points to automation stored in Git; Harness fetches the file at execution time.
3. An **IACM pipeline stage** selects the inventory and playbook, then runs the `IACMAnsiblePlugin` step on Kubernetes infrastructure.

This gives configuration runs the same logs, access controls, Git history, and audit trail as other Harness pipelines.

---

## What does this Tidbit demonstrate?

A complete Ansible run against a disposable Linux pod — **no cloud account or Terraform workspace needed**.

1. **Provision a Linux target** — run a local script that creates an SSH-enabled pod and ClusterIP service in Kubernetes.
2. **Generate the SSH credentials** — the script creates an ED25519 key pair; only the public key goes into the pod manifest.
3. **Secure the private key** — upload the private key as a Harness **File secret**, then reference it from an inventory variable.
4. **Create a static inventory** — add the pod's internal DNS name to the `linux` group and configure SSH over port `2222`.
5. **Register the Git-backed playbook** — point Harness to `playbooks/hello-world.yml` in your fork.
6. **Import and run the pipeline** — replace the placeholders in `.harness/pipeline.yaml`, import it, and run the `IACMAnsiblePlugin` step.
7. **Verify the result** — the playbook writes and reads a file on the Linux pod, then prints `Hello from Harness IaCM and Ansible!` in the pipeline logs.
8. **Override the greeting** — optionally add an inventory variable and run the same playbook again with different output.

The setup script provisions the demo target **before** the Harness run. The pipeline performs the Ansible configuration; it does not provision the Kubernetes deployment.

---

## Use Case and Benefits

### Use case

A platform team needs to configure Linux hosts consistently without manually connecting to each machine. The team keeps its Ansible automation in Git, defines target hosts and connection settings in Harness, stores SSH credentials securely, and runs configuration through a pipeline.

This Tidbit models that workflow with a disposable Kubernetes pod so you can learn it without a cloud account. The same Harness pattern can be adapted to existing Linux machines or combined with Terraform/OpenTofu provisioning and an appropriate inventory.

### Benefits

- **Separation of concerns** — keep infrastructure provisioning separate from host configuration while orchestrating both through Harness.
- **Version-controlled automation** — fetch playbooks from Git so reviews, branches, tags, and commit history remain part of the configuration workflow.
- **Secure credential handling** — reference the SSH private key through a Harness File secret instead of storing it in Git or exposing it in pipeline logs.
- **Repeatable configuration** — reuse the same playbook and inventory wiring across runs, with variables supplying environment-specific values.
- **Centralized visibility** — review Ansible output in pipeline logs and track executions through inventory activity history.
- **Low-friction learning** — run the complete scenario with one local Kubernetes target, without provisioning cloud infrastructure or creating a Terraform workspace.

---

## How it works

```text
scripts/provision-target.sh
  ├── ED25519 key pair
  │     ├── Public key  → Linux pod authorized keys
  │     └── Private key → Harness File secret
  ├── Deployment: iacm-ansible-target
  └── ClusterIP Service: iacm-ansible-target:2222

Harness IACM stage
  ├── Static inventory → iacm-ansible-target.NAMESPACE.svc + SSH variables
  ├── Playbook registration → playbooks/hello-world.yml in Git
  └── IACMAnsiblePlugin
        └── SSH :2222 → write /tmp/iacm-ansible-tidbit.txt → print greeting
```

The playbook uses `ansible.builtin.raw`, so the minimal target container does not need Python. Password and sudo access are disabled; the `ansible` login accepts only the generated key.

> **Demo networking:** The target service is not exposed outside the cluster. The inventory accepts a new SSH host key on first use, which is appropriate only for this disposable lab in a trusted cluster. Use verified host keys for real environments.

---

## Prerequisites

Before you start, make sure you have:

- A Harness account with **IaCM** enabled and permission to create/edit and execute pipelines, manage secrets, and create inventories and playbooks
- A GitHub account and a fork of this repository
- A GitHub Personal Access Token with read access to the fork
- A Kubernetes cluster with a Harness Delegate that can run pipeline pods
- Permission to create a Deployment and Service in a dedicated namespace
- A namespace that can pull `lscr.io/linuxserver/openssh-server` and allows the container to initialize as root; the SSH login itself is unprivileged
- Network access from the pipeline pods to the target's ClusterIP service on TCP `2222`
- `kubectl` and `ssh-keygen` installed locally, with a `kubectl` context for the same cluster

The Kubernetes connector and the local `kubectl` context must target the **same cluster**. Otherwise, the pipeline cannot resolve the target's cluster-local DNS name.

---

## Project Structure

```text
iacm-tidbits-ansible-playbook/
├── .harness/
│   └── pipeline.yaml          — IACM stage + IACMAnsiblePlugin run step
├── k8s/
│   └── target.yaml            — SSH-enabled Linux Deployment + ClusterIP Service
├── playbooks/
│   └── hello-world.yml        — Write and read a greeting on the remote pod
├── scripts/
│   └── provision-target.sh    — Generate/reuse the key pair and provision the target
├── .gitignore                 — Excludes the local private-key directory
└── README.md
```

---

## Step 1 — Fork and Clone the Repository

1. Fork this repository into your GitHub account.
2. Clone your fork and enter the directory:

   ```bash
   git clone https://github.com/YOUR_GITHUB_ACCOUNT/iacm-tidbits-ansible-playbook.git
   cd iacm-tidbits-ansible-playbook
   ```

You will commit the pipeline placeholder changes to this fork, and Harness will read the playbook from it.

---

## Step 2 — Create the Connectors

### GitHub connector

1. Go to **Project Settings → Connectors → + New Connector → GitHub**.
2. Name it `iacm-ansible-github`.
3. Select **Username and Token** authentication and enter your GitHub username and Personal Access Token.
4. Choose **Connect through Harness Platform** for a publicly accessible repository, or **Connect through a Harness Delegate** for a private network.
5. Test the connection and select **Save**.

### Kubernetes connector

1. Go to **Project Settings → Connectors → + New Connector → Kubernetes Cluster**.
2. Name it `iacm-ansible-k8s`.
3. Select **Use the credentials of a specific Harness Delegate**.
4. Select a Delegate running in the target cluster, test the connection, and select **Save**.

Use project-scoped connectors for the simplest setup. If you use account- or organization-scoped connectors, use the appropriate `account.` or `org.` prefix when a reference requires it.

---

## Step 3 — Provision the Linux Pod and SSH Key Pair

Set the cluster context and an existing dedicated namespace:

```bash
export KUBE_CONTEXT=YOUR_KUBECTL_CONTEXT
export KUBE_NAMESPACE=iacm-ansible-tidbit
```

If the namespace does not exist yet, create it:

```bash
kubectl --context "$KUBE_CONTEXT" create namespace "$KUBE_NAMESPACE"
```

Run the provisioning script:

```bash
./scripts/provision-target.sh
```

The script:

1. Verifies access to the namespace.
2. Creates `.secrets/iacm_ansible_target` and `.secrets/iacm_ansible_target.pub` if they do not exist.
3. Substitutes only the **public** key into `k8s/target.yaml` and applies it.
4. Waits for the `iacm-ansible-target` Deployment to become ready.
5. Prints the inventory host address and private-key location.

Expected connection details:

| Setting | Value |
|---|---|
| Host address | `iacm-ansible-target.iacm-ansible-tidbit.svc` |
| SSH user | `ansible` |
| SSH port | `2222` |
| Private key | `.secrets/iacm_ansible_target` |

If you use a different namespace, the host address becomes `iacm-ansible-target.YOUR_NAMESPACE.svc`.

Re-running the script reuses the existing key pair, so it does not invalidate the Harness secret. `KUBE_CONTEXT` is optional if your current `kubectl` context is the correct one. The `.secrets/` directory is git-ignored; do not print or commit its contents.

---

## Step 4 — Store the Private Key as a File Secret

1. Go to **Project Settings → Secrets → + New Secret → Secret File**.
2. Set the name to `IaCM Ansible Target Key` and note the generated identifier; for example, `iacm_ansible_target_key`.
3. Upload `.secrets/iacm_ansible_target` from the repository directory.
4. Use the Harness Secret Manager and select **Save**.

Use a **File secret**, not a Text secret. The private key remains local until this upload; it is never placed in the Kubernetes manifest. The next step references the secret without exposing its contents.

---

## Step 5 — Create the Static Inventory

1. Go to **Infrastructure → Inventories → + New Inventory**.
2. Set **Name** to `IaCM Ansible Tidbit Inventory`.
3. Select **Static**, then **Create**.
4. On the **Hosts** tab, select **+ New Host**. In **Host Configuration**, enter the address printed by the setup script:
   ```text
   iacm-ansible-target.iacm-ansible-tidbit.svc
   ```
   Leave **Select groups (optional)** empty; this field only assigns existing groups and cannot create one. Select **Apply Changes**.
5. Back on the **Hosts** tab, select **+ New Group** in the Groups/left panel. Set **Group name** to `linux`, select the host you just created under **Select hosts that belong to this group**, and select **Apply Changes**.
6. Open the inventory's **Variables** tab. Under **Ansible Variables**, add:

   | Key | Type | Value |
   |---|---|---|
   | `ansible_user` | String | `ansible` |
   | `ansible_port` | String | `2222` |
   | `ansible_ssh_common_args` | String | `-o StrictHostKeyChecking=accept-new` |
   | `ansible_ssh_private_key_file` | Secret | Select `IaCM Ansible Target Key` |

7. Select **Save Changes** and note the inventory identifier for the pipeline YAML.

The `linux` group must match `hosts: linux` in the playbook. Select the File secret through the secret variable; do not paste the private key or manually enter a `/harness/` path.

---

## Step 6 — Register the Playbook

1. Go to **Infrastructure → Playbooks → + New Playbook**.
2. Set **Name** to `IaCM Ansible Tidbit Playbook`.
3. Under **Repository**, configure:
   - **Git Provider:** Third-party Git provider
   - **Git Connector:** `iacm-ansible-github`
   - **Repository:** your fork of `iacm-tidbits-ansible-playbook`
   - **Git Fetch Type:** Latest from Branch
   - **Git Branch:** `main`
   - **File Path:** `playbooks/hello-world.yml`
4. Select **Save**.
5. Confirm that **Playbook Definition** displays the file, then note the playbook identifier for the pipeline YAML.

Harness stores these Git coordinates and fetches the current playbook content at each run. The file itself remains in your repository.

---

## Step 7 — Replace Placeholders and Import the Pipeline

1. Open `.harness/pipeline.yaml` in your fork and replace every placeholder:

   | Placeholder | Replace with |
   |---|---|
   | `YOUR_ORG_ID` | Harness organization identifier |
   | `YOUR_PROJECT_ID` | Harness project identifier |
   | `YOUR_K8S_CONNECTOR` | Kubernetes connector identifier, such as `iacm_ansible_k8s` |
   | `YOUR_K8S_NAMESPACE` | Namespace used in Step 3, such as `iacm-ansible-tidbit` |
   | `YOUR_PLAYBOOK_ID` | Identifier of `IaCM Ansible Tidbit Playbook` |
   | `YOUR_INVENTORY_ID` | Identifier of `IaCM Ansible Tidbit Inventory` |

2. Commit and push the updated YAML to the branch used for the import.
3. Go to **Infrastructure → Pipelines → Import from Git**.
4. Select `iacm-ansible-github`, your fork, and `.harness/pipeline.yaml`.
5. Select **Import** and save the pipeline as **IaCM Ansible Playbook Provisioning**.

The pipeline's Kubernetes namespace must be the same namespace containing `iacm-ansible-target`. The stage selects the playbook and inventory; the `IACMAnsiblePlugin` step runs them with the `run` command.

---

## Step 8 — Run and Verify

1. Go to **Infrastructure → Pipelines → IaCM Ansible Playbook Provisioning → Run**.
2. Open **Run Hello World Playbook** and watch the logs.
3. Confirm that the run includes:
   - **PLAY [Configure the Linux target]**
   - The remote write/read task against the target host
   - `Hello from Harness IaCM and Ansible!` in the debug output
   - A successful play recap with `unreachable=0` and `failed=0`
4. Open the inventory's **Activity History** tab to see the completed run.

The greeting comes from `/tmp/iacm-ansible-tidbit.txt` on the target pod, so its appearance confirms the complete Git → inventory → secret → SSH → playbook path.

---

## Optional — Override the Greeting from the Inventory

1. Open the inventory's **Variables** tab.
2. Under **Ansible Variables**, add a String variable:
   - **Key:** `tidbit_greeting`
   - **Value:** `Hello from my inventory!`
3. Select **Save Changes** and run the pipeline again.
4. Confirm that the debug output now shows your value.

The playbook uses this expression:

```yaml
{{ tidbit_greeting | default('Hello from Harness IaCM and Ansible!') }}
```

Remove the inventory variable to restore the default. Use non-sensitive text because the greeting appears in the logs.

---

## Cleanup

Delete the Harness resources in dependency order:

1. Pipeline `iacm_ansible_playbook_provisioning`
2. Registered playbook `IaCM Ansible Tidbit Playbook`
3. Inventory `IaCM Ansible Tidbit Inventory`
4. File secret `IaCM Ansible Target Key`

Remove only the demo Deployment and Service, not the namespace:

```bash
kubectl --context "$KUBE_CONTEXT" --namespace "$KUBE_NAMESPACE" \
  delete deployment/iacm-ansible-target service/iacm-ansible-target
```

Remove the local key material after deleting the Harness secret and inventory:

```bash
rm -f .secrets/iacm_ansible_target .secrets/iacm_ansible_target.pub
rmdir .secrets 2>/dev/null || true
```

---

## Common Issues & Tips

**The setup script says the namespace is missing or inaccessible**
- Confirm `KUBE_CONTEXT` points to the intended cluster, create the namespace, and verify your Kubernetes RBAC permissions.

**The target pod never becomes ready**
- Check that the cluster can pull `lscr.io/linuxserver/openssh-server:10.3_p1-r2-ls243` and that its security policy permits the image's root initialization. The `ansible` SSH session itself does not use root or sudo.

**The playbook cannot resolve or reach the host**
- Use `iacm-ansible-target.YOUR_NAMESPACE.svc`, not `localhost` or an external IP.
- Confirm the Kubernetes connector and local `kubectl` context use the same cluster and namespace.
- Allow TCP `2222` from pipeline pods to the target service through any NetworkPolicies.

**SSH returns `Permission denied (publickey)`**
- Confirm the private key was uploaded as a **File secret** and selected for the inventory's `ansible_ssh_private_key_file` Secret variable.
- Confirm the pod's public key still matches the local private key. If you generated a new pair, upload the new private key to the Harness secret before rerunning.
- Confirm `ansible_user` is `ansible` and `ansible_port` is `2222`.

**The playbook runs against no hosts**
- Confirm the host belongs to the `linux` group and the playbook still contains `hosts: linux`. Check the play recap rather than treating a zero-host run as a successful configuration.

**Harness cannot read the playbook**
- Verify the GitHub connector, repository, branch, and exact path `playbooks/hello-world.yml`. The connector needs read access to your fork.

**The imported pipeline contains unresolved references**
- Search `.harness/pipeline.yaml` for `YOUR_` and replace all six placeholders. Verify the playbook and inventory identifiers in their respective Harness pages.

---

## Resources

- [Configuration Management with Ansible](https://developer.harness.io/infrastructure-as-code-management/use-iacm/configuration-management)
- [Get Started with Ansible in IaCM](https://developer.harness.io/infrastructure-as-code-management/use-iacm/configuration-management/get-started)
- [Create Ansible Inventories](https://developer.harness.io/infrastructure-as-code-management/use-iacm/configuration-management/inventories)
- [Create Ansible Playbooks](https://developer.harness.io/infrastructure-as-code-management/use-iacm/configuration-management/playbooks)
- [Harness Secret Manager](https://developer.harness.io/harness-platform/use-harness-platform/secrets/secrets-management/harness-secret-manager-overview)
