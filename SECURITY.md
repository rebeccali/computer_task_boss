# Security Policy

## Supported versions

Task Boss is a small personal project. Only the latest code on `main` is supported; fixes are not backported.

## Reporting a vulnerability

Please **don't** open a public issue for security problems.

Report them privately through GitHub's [private vulnerability reporting](https://github.com/rebeccali/computer_task_boss/security/advisories/new) for this repository. Include:

- what the problem is and what an attacker could do with it,
- steps to reproduce, or a proof of concept,
- the macOS version and the Task Boss commit you tested.

You should get a reply within a week. Once a fix is ready, it will be released and the advisory published, crediting you unless you'd rather stay anonymous.

## Scope

Task Boss runs locally and makes no network requests. Things that are in scope include reading or writing files outside the task file, weekly note and `~/Library/Application Support/TaskBoss/`, the update staging flow (`scripts/stage-update.sh` and the in-app Restart), and the CI workflows in `.github/workflows/`.
