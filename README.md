# Torque vCenter samples

Sample [Torque](https://www.quali.com/torque/) blueprints that deploy virtual machines to
VMware vCenter, plus a blueprint that installs ESXi itself as a virtual machine (nested ESXi).

Everything runs on a plain Torque **Kubernetes agent**. No other Torque component is needed
inside your network.

| Blueprint | What it does | Where the image comes from |
|---|---|---|
| [`vm-from-template`](blueprints/vm-from-template.yaml) | Clones a VM template, optional Linux guest customization (host name, static IP or DHCP) | A VM template in vCenter |
| [`vm-from-ova-url`](blueprints/vm-from-ova-url.yaml) | Deploys an OVA/OVF and configures the guest with cloud-init (user, password or SSH key, static IP or DHCP) | Downloaded from an HTTP(S) URL (default: Ubuntu 24.04 cloud image) |
| [`vm-from-iso`](blueprints/vm-from-iso.yaml) | Creates an empty VM that boots an installer ISO | An ISO file on a datastore |
| [`nested-esxi`](blueprints/nested-esxi.yaml) | Installs ESXi unattended in a VM with nested virtualization, then checks the host answers | A stock ESXi installer ISO on a datastore |

All blueprint inputs such as datacenter, cluster, datastore, network, template, folder and ISO
file are **dropdowns filled live from vCenter**, through Torque's `vcenter` input source.

## How it fits together

```
Torque  ──►  Kubernetes agent (in your network)  ──►  vCenter :443 / ESXi hosts :443
               │
               ├─ Terraform grains (hashicorp/vsphere provider)
               ├─ Shell grains (govc, Python)
               └─ vcenter input source queries (launch-form dropdowns)
```

- **Credentials.** A Torque **vSphere credential** holds the vCenter URL, user and password. A grain that lists
  it under `authentication:` gets them as environment variables (`VSPHERE_SERVER`, `VSPHERE_USER`,
  `VSPHERE_PASSWORD`, and the `VMWARE_*` equivalents). The vSphere Terraform provider and `govc` pick them
  up, so no password appears in a blueprint.
- **Dropdowns.** The **`vcenter` input source** uses the same credential and the same agent to list vCenter
  inventory for the launch form.

## Setup (once per Torque account)

### 1. A Kubernetes agent that can reach vCenter

Add a Kubernetes agent (*Agents > Add Agent*) on any cluster that can reach vCenter on port 443.
Deploying from an OVA also needs port 443 to the ESXi hosts. Associate the agent with the space
you'll launch from. The runner pods need internet access for two things:
- downloading the Terraform providers and `govc`
- for `vm-from-ova-url`, the OVA itself

### 2. A vSphere credential

**In the UI:** *Settings > Credentials > Add > vSphere*. Fill in:
- **Server URL** `https://<vcenter>`. Keep the `https://` prefix.
- **User** and **Password**.
- **Validate certificate:** tick it only if vCenter has a trusted certificate.

**Or through the API:**

```bash
export TORQUE_TOKEN=<api token>          # TORQUE_URL defaults to https://portal.qtorque.io
VCENTER_URL=https://vcenter.example.com VCENTER_USER=svc-torque@vsphere.local \
SPACES=my-space ./setup/create-vsphere-credential.sh
```

```powershell
./setup/create-vsphere-credential.ps1 -TorqueToken $env:TORQUE_TOKEN `
    -VCenterUrl https://vcenter.example.com -VCenterUser svc-torque@vsphere.local -Spaces my-space
```

The vCenter user needs permission to create and delete VMs in the target folders, resource pools and
datastores. It also needs to browse and upload to datastores (`vm-from-iso`, `nested-esxi`).

### 3. The `vcenter` input source

The input source powers the dropdowns. It is created through the API (one call):

```bash
TORQUE_TOKEN=<api token> SPACES=my-space ./setup/create-vcenter-input-source.sh
```

```powershell
./setup/create-vcenter-input-source.ps1 -TorqueToken $env:TORQUE_TOKEN -Spaces my-space
```

It stores no vCenter details. Every blueprint input passes the agent, the credential and what to
list as overrides:

```yaml
Datastore:
  type: input-source
  source-name: vcenter
  depends-on: Agent, vCenter Credential, Datacenter
  overrides:
    - agent_name: '{{ .inputs.Agent }}'
    - credential_name: '{{ .inputs.["vCenter Credential"] }}'
    - resource_type: datastore            # datacenter, cluster, host, resource-pool, datastore, network,
    - filter_datacenter: '{{ .inputs.Datacenter }}'   # vm-folder-path, vm-template, datastore-file
```

To call it directly (for example to test a credential):

```bash
curl -X PUT "$TORQUE_URL/api/spaces/<space>/input_sources/vcenter/evaluation" \
  -H "Authorization: Bearer $TORQUE_TOKEN" -H "Content-Type: application/json" \
  -d '{"override_values":{"agent_name":"<agent>","credential_name":"<credential>","resource_type":"datastore"}}'
```

### 4. Add this repository to a space

*Space > Repositories > Add*, and name it **`torque-vcenter-samples`**. The blueprints reference their
Terraform and scripts by that store name. If you fork the repo under another name, change the
`store:` / `source:` lines in `blueprints/*.yaml` to match.

## The blueprints

### vm-from-template

Clones a VM template, given by name or by path in the VM folder tree. The template's guest OS type,
firmware, disk controller and NIC type are kept. The disk can grow but never shrinks.

Guest customization (host name, static IP or DHCP) is the standard vSphere Linux customization: the
template needs VMware Tools or open-vm-tools. For Windows templates or appliances, set *Customize
Guest* to `false`, or extend `terraform/vm-from-template` with a `windows_options` block.

Templates made from a cloud image (for example a VM deployed from the Ubuntu cloud OVA and turned
into a template) configure themselves with cloud-init and don't take vSphere guest customization:
the clone fails with *An error occurred while setting up network properties of the guest OS*. Set
*Customize Guest* to `false` for those, or use `vm-from-ova-url`, which drives cloud-init directly.

If the template has vApp properties (common for templates made from an OVA), the module adds the
client CD-ROM that vSphere needs to deliver them.

### vm-from-ova-url

Deploys an OVA or OVF from a URL. The runner pod downloads it and streams the disks to the ESXi host
you pick (the *Host* input), so the pod needs access to the URL and to that host.

The guest is configured through cloud-init's VMware guestinfo datasource:
- user, password and/or SSH key
- host name
- static IP or DHCP

This works for cloud images that ship cloud-init and open-vm-tools; it was tested with the Ubuntu
24.04 cloud image. For vendor appliances that take their settings as OVF properties, add a `vapp { properties = {...} }`
block to `terraform/vm-from-ova`.

### vm-from-iso

Creates an empty VM and attaches an ISO from any datastore. The VM powers on into the installer; open
its console in vCenter to install. This fits installers that carry their own answer file, Windows
media, and appliance ISOs.

### nested-esxi

Installs ESXi in a VM, unattended:

1. **`esxi-iso`** (shell grain): downloads the stock ESXi installer ISO from the datastore with `govc`. It then
   writes a kickstart file from the inputs:
   - root password
   - host name
   - static IP or DHCP
   - optional VLAN
   - SSH enabled

   It repacks the ISO with the kickstart inside and `ks=cdrom:/KS.CFG` on the boot line, and uploads it as
   `torque-nested-esxi/<environment-id>.iso`. Ending the environment deletes the ISO. The repack is pure
   Python ([`pycdlib`](https://github.com/clalancette/pycdlib), installed to a temp dir), so the
   runner needs no root and no extra tools. It keeps the BIOS and UEFI boot entries intact.
2. **`esxi-vm`** (Terraform): a VM with nested hardware virtualization, EFI and vmxnet3 that boots the
   ISO. Terraform waits until the installed ESXi reports its IP (installation takes 10-20 minutes).
3. **`verify`** (shell grain): waits for `https://<ip>/ui/` and logs in as root through the vSphere API.

Notes:
- **`Guest OS`:** must be a guest OS identifier the *physical* hosts know. vSphere 6.x only knows
  `vmkernel65Guest`, which is fine for installing ESXi 7.
- **Nested VMs:** for VMs *inside* the nested host to reach the network, the outer port group needs
  promiscuous mode and forged transmits (or MAC learning on a distributed switch).
- **`Allow Legacy CPU`:** adds `allowLegacyCPU=true`, which lets newer ESXi releases install on older
  physical CPUs. Unsupported by VMware; for labs only.
- **Waiting for the IP.** ESXi reports its IP to vCenter but no routes, so the VM module turns off
  the Terraform provider's "routable IP" check (`wait_for_guest_net_routable = false`).
- **Tested with:** ESXi 7.0 U2 installed on vSphere 6.7 hosts. ESXi 8 uses the same kickstart
  and boot options, but it hasn't been tried with this blueprint yet. Use `vmkernel8Guest` on vSphere 8 hosts.

## Things worth knowing

- **Turn off auto-tagging on vSphere grains.** Every Terraform grain here sets `tags: auto-tag: false`.
  Torque's auto-tagging adds a key/value `tags` map to each resource. In the vSphere provider, `tags` is a
  set of vCenter tag IDs, so the plan fails with *Inappropriate value for attribute "tags"*.
- **Server URL vs host name.** The credential stores the server as a URL. The vSphere Terraform provider
  wants a bare host name. The modules strip the scheme from `VSPHERE_SERVER`; set the `vcenter_server`
  variable to override.
- **Certificates.** The modules set `allow_unverified_ssl = true` by default (variable
  `allow_unverified_ssl`). Set it to `false` once vCenter has a trusted certificate.
- **Secrets in shell grains.** Torque prints every shell command in the grain log, so pass passwords
  through `env-vars:` and keep them off the command line. Values on the command line show up in the
  log even when the input is marked `sensitive`. `nested-esxi` does this.
- **Line endings.** Shell scripts must have LF line endings (`.gitattributes` enforces it). A script
  saved with Windows line endings fails in the runner with errors like `set: pipefail: invalid option name`.
- **Unique names.** Each blueprint appends the environment ID to the VM name, so two launches never
  collide.

## Layout

```
blueprints/              Torque blueprints (spec_version 2)
terraform/
  vm-from-template/      clone + guest customization
  vm-from-ova/           OVA/OVF from URL + cloud-init
  vm-from-iso/           empty VM + datastore ISO (also used for nested ESXi)
scripts/nested-esxi/     build (remaster_iso.py) / delete the kickstart ISO, verify the host
setup/                   create the vSphere credential and the vcenter input source (bash + PowerShell)
```
