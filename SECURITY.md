# Security policy

## Reporting a vulnerability

Please report suspected vulnerabilities privately, through GitHub's
[private vulnerability reporting][pvr] flow: open the **Security** tab of this
repository and choose **Report a vulnerability**. Do not open a public issue
for a security report.

[pvr]: https://docs.github.com/en/code-security/security-advisories/guidance-on-reporting-and-writing-information-about-vulnerabilities/privately-reporting-a-security-vulnerability

(If that form is unavailable, open an issue that says only that you have a
security report to make privately, without details, and the maintainer will
follow up to arrange a private channel.)

## Scope

This repository ships a Helm chart and the GitHub Actions workflows that
publish it. Reports that belong here include:

- the chart's rendered manifests (values, templates, RBAC, pod hardening,
  network policy) and any insecure default,
- its CI/CD: workflow triggers, `permissions:`, action pinning, and anything
  that can push to this repository or to `gh-pages`.

Vulnerabilities in the Lightpanda Browser itself — the container image this
chart deploys — belong upstream:
<https://github.com/lightpanda-io/browser>.

## What to expect

Acknowledgement of the report, an assessment of the impact on the chart and
its published releases, and a fixed chart version published through the normal
release flow (`release.yaml`), with the issue referenced in the commit.
