# Contributing

Thanks for your interest in improving these guides and scripts.

## Getting Started

1. Fork the repo and create a branch: `git checkout -b fix/your-description`
2. Make your changes
3. Test any scripts or steps you modify (see Testing below)
4. Open a pull request with a clear description of what changed and why

## Guide Contributions

- Use clear, numbered steps that a newcomer can follow
- Include expected output for commands where it helps
- Note which Kubespray/Kubernetes versions you verified against
- Keep IPs and hostnames generic (use the 172.16.16.x range from the Vagrantfile)

## Script Contributions

- Test your script end-to-end on a fresh Vagrant cluster before submitting
- Ensure variables sourced from `config/cluster-config.sh` — no hardcoded personal values
- Add a usage message (`--help`) if the script takes arguments

## Testing

```bash
# Spin up the test cluster
vagrant up

# Follow the relevant guide to deploy
vagrant ssh config-vm
```

## Reporting Issues

Open a GitHub issue with:
- Which guide or script
- What you expected vs what happened
- Your Vagrant provider (VirtualBox / libvirt), host OS, and Kubespray version

## Questions

Open a GitHub Discussion for general questions rather than issues.
