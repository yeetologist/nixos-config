## Rules
- **Keep comments:** write concise *why* comments for workarounds, flags, and hardware quirks; don't strip useful comments.
- **Do not loosen checks:** fix `./scripts/check.sh` failures instead of silencing them unless unavoidable.
- **Verify options and packages against the pinned flake — do not guess:**
  ```sh
  nix eval --json --no-warn-dirty .#nixosConfigurations.tuf.options.services.<name> --apply 'x: builtins.attrNames x'
  nix eval --json --no-warn-dirty .#nixosConfigurations.tuf.options.services.<name>.<opt> --apply 'o: { type = o.type.description; desc = o.description or ""; }'
  nix eval --no-warn-dirty .#nixosConfigurations.tuf.pkgs.<pkgName>.meta.description
  ```

## Gotchas
- `llm-agents` intentionally omits `inputs.nixpkgs.follows` to hit `cache.numtide.com` prebuilt binaries.
- `hosts/vmware-vm` uses `system.replaceDependencies` (IFD), so eval checks target `tuf`.
- Never bump `home.stateVersion` / `system.stateVersion`; `networking.hostName` is intentionally `""` (lives in `/etc/hostname`).

## Verification Gate (Before Every Commit)
```sh
./scripts/check.sh
```
- Fast static-only loop: `./scripts/check.sh --fast`
- Auto-format Nix: `alejandra .`
- Apply live (when asked): `up`
