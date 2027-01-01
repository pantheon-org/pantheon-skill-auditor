# Changelog

## [0.7.0](https://github.com/pantheon-org/pantheon-skill-auditor/compare/v0.6.0...v0.7.0) (2027-01-01)


### Features

* **action:** report which repositories use the action ([#149](https://github.com/pantheon-org/pantheon-skill-auditor/issues/149)) ([477aa1e](https://github.com/pantheon-org/pantheon-skill-auditor/commit/477aa1ed1cdce6c9d4cb83df4beed82752ab148d))
* **evaluate:** compare and prune skills kept outside skills/ ([#148](https://github.com/pantheon-org/pantheon-skill-auditor/issues/148)) ([ad1bcb1](https://github.com/pantheon-org/pantheon-skill-auditor/commit/ad1bcb1de5f5a2450b501a3bdfdf8e32af27574b))


### Bug Fixes

* **install:** leave saved audits out of the bundled skill ([#145](https://github.com/pantheon-org/pantheon-skill-auditor/issues/145)) ([cd47b8e](https://github.com/pantheon-org/pantheon-skill-auditor/commit/cd47b8e7d91f4e1ebad1e839a126fad165a1df0e))
* **scorer:** make the scorer and the skill's documented rules agree ([#155](https://github.com/pantheon-org/pantheon-skill-auditor/issues/155)) ([8746583](https://github.com/pantheon-org/pantheon-skill-auditor/commit/8746583e6c94acb629706fdd21403e97c524502f))

## [0.6.0](https://github.com/pantheon-org/pantheon-skill-auditor/compare/v0.5.0...v0.6.0) (2027-01-01)


### Features

* **action:** audit skills from the action ([#138](https://github.com/pantheon-org/pantheon-skill-auditor/issues/138)) ([81045e9](https://github.com/pantheon-org/pantheon-skill-auditor/commit/81045e93f398d69476033d0b281da1926fdeaed0))
* **action:** save audits through a pull request and flag score drops ([#141](https://github.com/pantheon-org/pantheon-skill-auditor/issues/141)) ([a000768](https://github.com/pantheon-org/pantheon-skill-auditor/commit/a00076851866ff3f2ed2d9498c2786dc8288abe6))
* **evaluate:** record the auditor version in stored audits ([#132](https://github.com/pantheon-org/pantheon-skill-auditor/issues/132)) ([958dd70](https://github.com/pantheon-org/pantheon-skill-auditor/commit/958dd7092146172c1d8551a0919fc7fe330a2b71))

## [0.5.0](https://github.com/pantheon-org/pantheon-skill-auditor/compare/v0.4.0...v0.5.0) (2026-11-28)


### Features

* **validator:** add --allow-nested-paths and --exclude-token-paths ([#59](https://github.com/pantheon-org/pantheon-skill-auditor/issues/59)) ([a491199](https://github.com/pantheon-org/pantheon-skill-auditor/commit/a491199a61436c4f640468d575146bb7aa895da2))
* **validator:** add -o compact output ([#61](https://github.com/pantheon-org/pantheon-skill-auditor/issues/61)) ([e74d984](https://github.com/pantheon-org/pantheon-skill-auditor/commit/e74d9840eedb538b2319bd8f052dc29244aeb966))
* **validator:** add offline security checks ([#62](https://github.com/pantheon-org/pantheon-skill-auditor/issues/62)) ([5d79f4d](https://github.com/pantheon-org/pantheon-skill-auditor/commit/5d79f4d95d115bd288ee90874b0d2a5c8b1766ea)), closes [#52](https://github.com/pantheon-org/pantheon-skill-auditor/issues/52)
* **validator:** allow security findings by marker or flag ([#64](https://github.com/pantheon-org/pantheon-skill-auditor/issues/64)) ([efda5e8](https://github.com/pantheon-org/pantheon-skill-auditor/commit/efda5e8d2996879533da23a6845dd9d5efae15ce))
* **validator:** detect chinese imperative sentences ([#58](https://github.com/pantheon-org/pantheon-skill-auditor/issues/58)) ([4b4d90f](https://github.com/pantheon-org/pantheon-skill-auditor/commit/4b4d90f9a61382b5e03b0301dd5b6f06b7bc757e))
* **validator:** discover skills below a path with --max-depth ([#60](https://github.com/pantheon-org/pantheon-skill-auditor/issues/60)) ([7dbbd6f](https://github.com/pantheon-org/pantheon-skill-auditor/commit/7dbbd6f93d1f0239df932931096eaa2827d164e0))
* **validator:** run the security checks in check ([#63](https://github.com/pantheon-org/pantheon-skill-auditor/issues/63)) ([093a99e](https://github.com/pantheon-org/pantheon-skill-auditor/commit/093a99e87584eb1006a796e86b5d7fd1863361d5))


### Bug Fixes

* **validator:** port upstream skill-validator v1.8.0 read and frontmatter fixes ([#56](https://github.com/pantheon-org/pantheon-skill-auditor/issues/56)) ([3941bfd](https://github.com/pantheon-org/pantheon-skill-auditor/commit/3941bfd46a1a55300d2aa389d04ec8eec58f47fb))
* **validator:** read artifacts and probe files through the read guard ([#57](https://github.com/pantheon-org/pantheon-skill-auditor/issues/57)) ([3d7a7c3](https://github.com/pantheon-org/pantheon-skill-auditor/commit/3d7a7c38d6717557033068b5b23a22ba80f26594))

## [0.4.0](https://github.com/pantheon-org/pantheon-skill-auditor/compare/v0.3.1...v0.4.0) (2026-11-07)


### Features

* **cli:** add a completion subcommand ([#26](https://github.com/pantheon-org/pantheon-skill-auditor/issues/26)) ([ca47a0d](https://github.com/pantheon-org/pantheon-skill-auditor/commit/ca47a0d691d3d4ac311b809fb12d9f88d97aa243))
