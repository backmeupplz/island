# Contributing

Thanks for taking an interest in island.

- **Bugs and ideas:** open an issue. For anything that touches the security
  model, read "Against the edge" in [SPEC.md](SPEC.md) first; a change that
  weakens one of those guarantees is a defect, whatever it adds.
- **Security problems:** please do not open a public issue. Use GitHub's
  private vulnerability reporting on this repository instead.
- **Pull requests:** keep them small and focused, and make sure
  `nix flake check` passes. Run `nix run .#fmt` before committing.
- **Design changes:** update SPEC.md in the same pull request, so the
  specification and the code never disagree.
- **No private data:** never commit real addresses, keys, hostnames or a
  filled-in `mobile/assets/deployment.json`. Tests and examples use private or
  documentation address ranges and invented names.

By contributing you agree that your work is released under the
[MIT License](LICENSE).
