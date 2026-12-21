# CLAUDE.md

Before writing or changing code in this repository, read [README.md](README.md) and
[ARCHITECTURE.md](ARCHITECTURE.md).

- Backend code follows the groundwork `backend-clean-architecture` skill (NestJS + TypeORM
  reference). ARCHITECTURE.md wins where they differ.
- `scripts/check-layers.sh` must pass (`npm run lint`). Fix a violation by moving the code to the
  right layer. Never edit the check, `.groundwork/layers`, its vendor list or its `exception=` lines to make it pass, unless
  asked.
- Build features through the groundwork chain (`feature-development` or `pair-development`); each
  backend task in the plan names its Placement (module, layer, port, route).
