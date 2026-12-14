# Contributing to Task Boss

Thanks for your interest in improving Task Boss! Bug reports, ideas, docs fixes and code are all welcome.

By taking part you agree to follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## Reporting bugs and asking for features

- Search [existing issues](https://github.com/rebeccali/computer_task_boss/issues) first.
- Use the bug report or feature request template. For bugs, include your macOS version, your Mac's chip, and steps to reproduce.
- Security problems go through [SECURITY.md](SECURITY.md), not public issues.
- Please don't paste your real task file or notes into an issue; a small made-up example is enough.

## Development setup

You need macOS 14+ on Apple silicon and Xcode 15+ (or the Command Line Tools).

```bash
git clone https://github.com/<you>/computer_task_boss.git
cd computer_task_boss
make test    # run the tests
make run     # build dist/Task Boss.app and open it
```

`make run` uses the same settings and task file as an installed copy. To try a change without touching your real tasks, point **Settings → Task List** at a scratch file, or run `dist/Task\ Boss.app/Contents/MacOS/TaskBoss --render-previews /tmp/previews` to render the prompt with sample data.

## Making a change

1. Fork the repo and create a branch from `main`.
2. Keep logic in `Sources/TaskBossCore/` where it can be tested, and add or update tests in `Tests/TaskBossCoreTests/`. UI code lives in `Sources/TaskBossApp/`.
3. If you add a test, also register it in `scripts/run-tests.sh`, which runs the suite on machines without a full Xcode install.
4. Run `make test` and `make app` before opening a pull request.
5. Update `README.md` if you change behavior or settings.
6. Keep pull requests focused on one change, and fill in the pull request template. For visual changes, add a before/after screenshot.

There's no strict style guide: match the surrounding code, prefer clear names over comments, and keep the app dependency-free.

## Commit messages

Short, imperative summaries work well, optionally with a [Conventional Commits](https://www.conventionalcommits.org/) prefix like `feat:`, `fix:`, `docs:`, `ci:` or `test:`.

## License

By contributing, you agree that your contributions will be licensed under the [MIT License](LICENSE).
