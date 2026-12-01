# Contributing

1. Build with `./install.sh`, or `cd app && npm install && npm run build` followed by `cargo build --release`.
2. Run `./scripts/check` before opening a pull request. It runs rustfmt, clippy, the Rust tests, tsc, eslint, the
   Swift build on macOS, and a check that the web app and the Mac app call the same API endpoints. CI runs the same
   script.
3. A feature that adds an endpoint adds it to both apps.
4. Code carries no comments; the reason behind a non-obvious rule goes to [docs/architecture.md](docs/architecture.md).
5. Prompts for the model live in `skill/*-prompt.md`. A change to one comes with the before and after output on a few
   real sessions in the pull request.
