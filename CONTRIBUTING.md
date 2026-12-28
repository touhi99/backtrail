# Contributing

1. Build with `./install.sh`, or `cargo build --release` for the binary and `mac/build.sh` for the Mac app.
2. Run `./scripts/check` before opening a pull request. It runs rustfmt, clippy, the Rust tests, the
   Swift build on macOS and a shell syntax check.
3. Code carries no comments; the reason behind a non-obvious rule goes to [docs/architecture.md](docs/architecture.md).
4. Prompts for the model live in `skill/*-prompt.md`. A change to one comes with the before and after output on a few
   real sessions in the pull request.
