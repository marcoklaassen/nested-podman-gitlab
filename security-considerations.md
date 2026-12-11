## Disadvantages and Security Considerations

While this setup is significantly more secure than `--privileged` mode, there are important trade-offs and residual risks to understand before deploying in production.

### Unmasked `/proc` and `/sys`

The `security_opt` configuration includes `unmask=/proc/*` and `unmask=/sys/*`. Container runtimes normally mask sensitive pseudo-files such as `/proc/kcore`, `/proc/sysrq-trigger`, and `/proc/mem` to prevent direct kernel memory access or system control. Unmasking these increases the kernel attack surface: a kernel vulnerability could be more easily exploited from within a CI job.

### Disabled seccomp and SELinux

`seccomp=unconfined` removes the syscall filter that blocks ~300 dangerous system calls by default. `label=disable` disables SELinux/AppArmor process confinement. These are among the most effective defenses against container escape. With both disabled, a kernel or runtime escape vulnerability has no additional enforcement layer to contain it.

### Shared Host Podman Socket

The runner connects to `unix:///run/user/1000/podman/podman.sock` - the **host user's Podman socket**. Any CI job has effective control over the host-level Podman daemon. A malicious or compromised pipeline could:

- Pull and run arbitrary containers on the host
- Mount and read host volumes from those containers
- Persist processes after the CI job exits

This is functionally equivalent to Docker socket exposure, a well-known privilege escalation vector.

### `/dev/fuse` and `/dev/net/tun` Access

`/dev/fuse` enables FUSE filesystem mounting from within the container, which can be misused to mount arbitrary filesystems or exploit FUSE kernel vulnerabilities. `/dev/net/tun` enables creation of virtual network interfaces, which could be used to intercept or manipulate host network traffic.

### Trusted Pipeline Code Required

This setup implicitly trusts all code running in a CI job. A supply chain compromise (malicious dependency, compromised contributor) gives the pipeline access to all the above. Consider restricting which branches or users can trigger pipelines, and use GitLab's protected runners feature to limit exposure.

### Not Suitable for Multi-Tenant Use

This configuration assumes a single trust boundary (one team or project per runner). Running jobs from mutually untrusted projects on the same runner with these settings creates cross-project escape paths. Use separate runner pools per trust boundary.

---

### OpenShift / Kubernetes Executor Variant

When using the GitLab Kubernetes executor on OpenShift, enabling rootless nested containers requires additional relaxations with their own risks:

| Relaxation | Why needed | Risk |
|---|---|---|
| `procMount: Unmasked` | Rootless Podman needs unmasked `/proc` to set up nested PID namespaces | Same `/proc` exposure as above |
| `allowPrivilegeEscalation: true` | Required for `newuidmap`/`newgidmap` SETUID helpers used in user namespace mapping | Processes inside the container can gain elevated capabilities |
| Capabilities: `SETUID`, `SETGID`, `CHOWN` | User namespace UID/GID mapping | These are non-trivial capabilities that can be abused |
| Custom SCC (`gitlab-runner-nested`) | Grants the above relaxations via OpenShift admission | More permissive than the default `restricted-v2` SCC |
| MutatingAdmissionWebhook | Required to inject `procMount: Unmasked` into CI job pods | Adds a privileged cluster component; if compromised, can modify any pod spec in the namespace |

The Kubernetes approach is **more constrained than the VM/Docker approach** (no shared socket, no seccomp disable, SELinux `container_engine_t` type enforced), but `procMount: Unmasked` + `allowPrivilegeEscalation` together represent a meaningful increase in attack surface over a standard restricted pod.
