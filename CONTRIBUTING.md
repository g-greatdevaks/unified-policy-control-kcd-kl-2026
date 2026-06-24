# Contributing to the Workshop

Thank you for your interest in contributing to this repository. This guide outlines how to submit issues or contribute code modifications.

## 🤝 Code of Conduct

All participants are expected to maintain professional and community-safe interactions.

## 🐛 Reporting Issues

If you encounter bugs in the bootstrap scripts, manifest syntax issues, or typo errors in the documentation, please open an Issue on GitHub with:

- A descriptive title.
- Steps to reproduce the error.
- Local environment specifications (OS, Docker, and tool versions).

## 🚀 Submitting Pull Requests

To submit a code change:

1. Fork the repository.
2. Create a feature branch: `git checkout -b feature/your-feature-name`.
3. Enforce linting and formatting rules locally:
   ```bash
   make pre-commit-install
   make run-pre-commit
   ```
4. Commit changes following standard Git conventions.
5. Submit a Pull Request targeting the default branch.
